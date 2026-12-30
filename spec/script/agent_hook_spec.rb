# frozen_string_literal: true

require "rails_helper"
require "open3"
require "socket"
require "tmpdir"

# The hook is a script on somebody else's machine, so it is run here the way
# an agent runs it: as its own process, fed the agent's JSON, with a home
# folder of its own and a socket standing in for the app. What it posts is
# what is checked.
RSpec.describe "script/agent-hook, on what a session used" do
  let(:home) { Dir.mktmpdir("agent-hook-home") }

  after { FileUtils.remove_entry(home) }

  def lines(*entries) = entries.map { |entry| JSON.generate(entry) }.join("\n")

  def write(path, content)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
    path
  end

  # Runs the hook and answers with every usage report it posted.
  def reported(agent, input, stdin: true)
    server = TCPServer.new("127.0.0.1", 0)
    posts = []
    listener = Thread.new do
      loop do
        client = server.accept
        head = +""
        while (line = client.gets) && line != "\r\n" do head << line end
        posts << [ head[/\APOST (\S+)/, 1], JSON.parse(client.read(head[/content-length: (\d+)/i, 1].to_i)) ]
        client.write("HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n")
        client.close
      end
    end

    env = { "HOME" => home, "CODEX_HOME" => File.join(home, ".codex"), "TZ" => "UTC",
            "MULTITASKING_URL" => "http://127.0.0.1:#{server.addr[1]}", "MULTITASKING_TOKEN" => "token" }
    arguments = stdin ? [ agent ] : [ agent, JSON.generate(input) ]
    Open3.capture2e(env, RbConfig.ruby, Rails.root.join("script/agent-hook").to_s, *arguments, stdin_data: stdin ? JSON.generate(input) : "")

    posts.select { |path, _| path == "/inbox/usage" }.map(&:last)
  ensure
    listener&.kill
    server&.close
  end

  describe "Claude Code" do
    def reply(id, at, output:, input: 10, written: 0, read: 0)
      { type: "assistant", timestamp: at,
        message: { id: id, usage: { input_tokens: input, cache_creation_input_tokens: written, cache_read_input_tokens: read, output_tokens: output } } }
    end

    let(:transcript) { File.join(home, "projects", "session-1.jsonl") }
    let(:stop) { { hook_event_name: "Stop", session_id: "session-1", transcript_path: transcript, cwd: home } }

    # Claude Code writes one line a block, each carrying the whole message's
    # usage. Counting lines would count a three-block message three times.
    it "counts a message once however many lines it is written on, at the highest count" do
      write(transcript, lines(
        { type: "user", timestamp: "2026-12-29T10:00:00Z", message: { content: "Fix the navbar" } },
        reply("msg_1", "2026-12-29T10:00:05Z", input: 10, written: 90, read: 5_000, output: 1),
        reply("msg_1", "2026-12-29T10:00:06Z", input: 10, written: 90, read: 5_000, output: 40),
        reply("msg_1", "2026-12-29T10:00:07Z", input: 10, written: 90, read: 5_000, output: 40),
        reply("msg_2", "2026-12-30T09:00:00Z", input: 7, read: 6_000, output: 20)
      ))

      expect(reported("claude", stop).sole).to include(
        "agent" => "claude", "external_id" => "session-1",
        "days" => [ { "day" => "2026-12-29", "input_tokens" => 100, "cached_tokens" => 5_000, "output_tokens" => 40 },
                    { "day" => "2026-12-30", "input_tokens" => 7, "cached_tokens" => 6_000, "output_tokens" => 20 } ]
      )
    end

    it "counts what the session's subagents used as the session's" do
      write(transcript, lines(reply("msg_1", "2026-12-30T09:00:00Z", output: 20)))
      write(File.join(home, "projects", "session-1", "subagents", "agent-a1.jsonl"), lines(reply("msg_9", "2026-12-30T09:01:00Z", output: 300)))

      expect(reported("claude", stop).sole["days"]).to eq([ { "day" => "2026-12-30", "input_tokens" => 20, "cached_tokens" => 0, "output_tokens" => 320 } ])
    end

    it "sends the limits the status line wrote down, with when it heard them" do
      write(transcript, lines(reply("msg_1", "2026-12-30T09:00:00Z", output: 20)))
      write(File.join(home, ".config/multitasking/claude-limits.json"), JSON.generate(
        at: 1_798_650_000,
        rate_limits: { five_hour: { used_percentage: 12.4, resets_at: 1_798_660_000 }, seven_day: { used_percentage: 40.2, resets_at: 1_799_000_000 } }
      ))

      expect(reported("claude", stop).sole).to include(
        "seen_at" => 1_798_650_000,
        "limits" => [ { "window_minutes" => 300, "used_percent" => 12.4, "resets_at" => 1_798_660_000 },
                      { "window_minutes" => 10_080, "used_percent" => 40.2, "resets_at" => 1_799_000_000 } ]
      )
    end

    it "sends tokens with no limit when no status line is set up" do
      write(transcript, lines(reply("msg_1", "2026-12-30T09:00:00Z", output: 20)))

      expect(reported("claude", stop).sole).not_to include("limits")
    end

    # A question mid-turn is a ping, not the end of one. Re-reading a long
    # transcript before every tool would slow the agent down for nothing.
    it "reports only when a turn ends" do
      write(transcript, lines(reply("msg_1", "2026-12-30T09:00:00Z", output: 20)))

      expect(reported("claude", stop.merge(hook_event_name: "Notification", message: "Claude needs you"))).to be_empty
    end
  end

  describe "Codex" do
    def counted(at, input:, cached:, output:, limits: nil)
      { timestamp: at, type: "event_msg",
        payload: { type: "token_count", info: { total_token_usage: { input_tokens: input, cached_input_tokens: cached, output_tokens: output } }, rate_limits: limits } }
    end

    let(:rollout) { File.join(home, ".codex/sessions/2026/12/29/rollout-2026-12-29T10-00-00-thread-1.jsonl") }
    let(:turn) { { type: "agent-turn-complete", "thread-id": "thread-1", cwd: home, "input-messages": [ "Fix the navbar" ] } }
    let(:week) { { primary: { used_percent: 41.0, window_minutes: 10_080, resets_at: 1_799_205_122 }, secondary: nil, plan_type: "pro" } }

    # Codex writes a running total, not what each turn used.
    it "gives each day how far the thread's total moved that day" do
      write(rollout, lines(
        { timestamp: "2026-12-29T10:00:00Z", type: "session_meta", payload: { id: "thread-1" } },
        counted("2026-12-29T10:01:00Z", input: 1_000, cached: 600, output: 50),
        counted("2026-12-29T10:01:00Z", input: 1_000, cached: 600, output: 50),
        counted("2026-12-29T23:00:00Z", input: 3_000, cached: 2_000, output: 90),
        counted("2026-12-30T08:00:00Z", input: 3_500, cached: 2_300, output: 100, limits: week)
      ))

      expect(reported("codex", turn, stdin: false).sole).to include(
        "agent" => "codex", "external_id" => "thread-1", "plan" => "pro", "seen_at" => "2026-12-30T08:00:00Z",
        "days" => [ { "day" => "2026-12-29", "input_tokens" => 1_000, "cached_tokens" => 2_000, "output_tokens" => 90 },
                    { "day" => "2026-12-30", "input_tokens" => 200, "cached_tokens" => 300, "output_tokens" => 10 } ],
        "limits" => [ { "window_minutes" => 10_080, "used_percent" => 41.0, "resets_at" => 1_799_205_122 } ]
      )
    end

    it "reports nothing for a thread it cannot find" do
      expect(reported("codex", turn, stdin: false)).to be_empty
    end
  end

  describe "Antigravity" do
    it "adds up each step's tokens, and sends no limit because it is told none" do
      transcript = write(File.join(home, "brain/conversation-1/transcript.jsonl"), lines(
        { type: "USER_INPUT", created_at: "2026-12-30T09:00:00Z", content: "<USER_REQUEST>Fix the navbar</USER_REQUEST>" },
        { type: "PLANNER_RESPONSE", created_at: "2026-12-30T09:00:05Z", input_tokens: 1_400, cache_read_tokens: 0, output_tokens: 160 },
        { type: "PLANNER_RESPONSE", created_at: "2026-12-30T09:00:09Z", input_tokens: 350, cache_read_tokens: 1_450, output_tokens: 240 }
      ))

      report = reported("antigravity", { hookEventName: "Stop", conversationId: "conversation-1", transcriptPath: transcript, cwd: home }).sole

      expect(report).to include("agent" => "antigravity", "external_id" => "conversation-1",
                                "days" => [ { "day" => "2026-12-30", "input_tokens" => 1_750, "cached_tokens" => 1_450, "output_tokens" => 400 } ])
      expect(report).not_to include("limits")
    end
  end
end
