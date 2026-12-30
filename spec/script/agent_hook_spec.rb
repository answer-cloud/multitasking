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

  # What one run of the hook said, how it ended, and everything it posted.
  let(:run_of_the_hook) do
    Struct.new(:said, :status, :posts) do
      def usage = posts.select { |path, _| path == "/inbox/usage" }.map(&:last)
      def tasks = posts.select { |path, _| path == "/inbox/tasks" }.map(&:last)
    end
  end

  after { FileUtils.remove_entry(home) }

  def lines(*entries) = entries.map { |entry| JSON.generate(entry) }.join("\n")

  def write(path, content)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
    path
  end

  # Runs the hook as its own process against a socket that answers each post
  # with the next of `answers`, then 204 for the rest.
  def run(*arguments, stdin: "", answers: [], env: {})
    server = TCPServer.new("127.0.0.1", 0)
    posts = []
    listener = Thread.new do
      loop do
        client = server.accept
        head = +""
        while (line = client.gets) && line != "\r\n" do head << line end
        posts << [ head[/\APOST (\S+)/, 1], JSON.parse(client.read(head[/content-length: (\d+)/i, 1].to_i)) ]
        client.write("HTTP/1.1 #{answers.shift || "204 No Content"}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
        client.close
      end
    end

    said, status = Open3.capture2e(surroundings(server).merge(env), RbConfig.ruby, Rails.root.join("script/agent-hook").to_s, *arguments, stdin_data: stdin)

    run_of_the_hook.new(said, status, posts)
  ensure
    listener&.kill
    server&.close
  end

  # A home folder of its own, so nothing on the machine running the specs is
  # read or reported, and no waiting between posts.
  def surroundings(server)
    { "HOME" => home, "CODEX_HOME" => File.join(home, ".codex"), "CLAUDE_CONFIG_DIR" => File.join(home, ".claude"), "TZ" => "UTC",
      "MULTITASKING_URL" => "http://127.0.0.1:#{server.addr[1]}", "MULTITASKING_TOKEN" => "token", "MULTITASKING_PACE" => "0" }
  end

  # Every usage report the hook posted for one agent's hook input.
  def reported(agent, input, stdin: true)
    (stdin ? run(agent, stdin: JSON.generate(input)) : run(agent, JSON.generate(input))).usage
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

  # A run that only does a chore has nothing in it to review. The scheduled
  # one that notes down the plan's limits would otherwise put three tasks a
  # day on somebody's list.
  describe "a session that asks for no task" do
    let(:transcript) { File.join(home, "projects", "session-1.jsonl") }
    let(:stop) { { hook_event_name: "Stop", session_id: "session-1", transcript_path: transcript, cwd: home } }
    let(:scheduled) { "<scheduled-task name=\"refresh-limit\">\nDone: no task\n\nRefresh one small file.\n</scheduled-task>" }

    def session(opening)
      write(transcript, lines(
        { type: "queue-operation", operation: "enqueue", content: opening },
        { type: "user", message: { content: opening } },
        { type: "assistant", timestamp: "2026-12-30T09:00:00Z", message: { id: "msg_1", usage: { input_tokens: 10, output_tokens: 20 } } }
      ))
    end

    it "puts nothing on the list when it finishes, and still counts what it used" do
      session(scheduled)

      finished = run("claude", stdin: JSON.generate(stop))

      expect(finished.tasks).to be_empty
      expect(finished.usage.sole["days"]).to eq([ { "day" => "2026-12-30", "input_tokens" => 10, "cached_tokens" => 0, "output_tokens" => 20 } ])
    end

    # Nobody is watching a scheduled run, so being stuck is the one thing
    # worth hearing about.
    it "still says so when it is waiting for you" do
      session(scheduled)

      waiting = run("claude", stdin: JSON.generate(stop.merge(hook_event_name: "Notification", message: "Claude needs your permission")))

      expect(waiting.tasks.sole["title"]).to start_with("Claude needs you")
    end

    it "makes a task as usual for a session that only mentions the words" do
      session("Why does the hook say Done: no task for some runs?")

      expect(run("claude", stdin: JSON.generate(stop)).tasks.sole["title"]).to start_with("Review Claude")
    end

    it "makes a task as usual for a scheduled run that does not ask" do
      session("<scheduled-task name=\"heartbeat\">\nCheck the servers.\n</scheduled-task>")

      expect(run("claude", stdin: JSON.generate(stop)).tasks.sole["title"]).to start_with("Review Claude")
    end
  end

  # Somebody who has just installed the hook shows nothing until each agent
  # next finishes a turn. `catch-up` sends the week they already had.
  describe "catch-up" do
    def claude_session(id, output: 20)
      write(File.join(home, ".claude/projects/-Users-sam-app/#{id}.jsonl"), lines(
        { type: "assistant", timestamp: "2026-12-30T09:00:00Z", message: { id: "msg_#{id}", usage: { input_tokens: 10, output_tokens: output } } }
      ))
    end

    def codex_thread(id)
      write(File.join(home, ".codex/sessions/2026/12/29/rollout-2026-12-29T10-00-00-#{id}.jsonl"), lines(
        { timestamp: "2026-12-29T10:01:00Z", type: "event_msg",
          payload: { type: "token_count", info: { total_token_usage: { input_tokens: 1_000, cached_input_tokens: 600, output_tokens: 50 } } } }
      ))
    end

    def antigravity_conversation(id)
      write(File.join(home, ".gemini/antigravity/brain/#{id}/.system_generated/logs/transcript.jsonl"), lines(
        { type: "PLANNER_RESPONSE", created_at: "2026-12-30T09:00:05Z", input_tokens: 1_400, cache_read_tokens: 0, output_tokens: 160 }
      ))
    end

    it "sends what each agent's recent sessions used, and makes no task of any of them" do
      claude_session("session-1")
      claude_session("session-2")
      codex_thread("thread-1")
      antigravity_conversation("conversation-1")

      caught_up = run("catch-up")

      expect(caught_up.usage.map { |report| report.values_at("agent", "external_id") }).to contain_exactly(
        %w[claude session-1], %w[claude session-2], %w[codex thread-1], %w[antigravity conversation-1]
      )
      expect(caught_up.usage.find { |report| report["agent"] == "codex" }["days"]).to eq(
        [ { "day" => "2026-12-29", "input_tokens" => 400, "cached_tokens" => 600, "output_tokens" => 50 } ]
      )
      expect(caught_up.tasks).to be_empty
      expect(caught_up.said).to include("Sent Claude Code 2, Codex 1, Antigravity 1.")
      expect(caught_up.status).to be_success
    end

    # The usage page is the last seven days. An older session would be a
    # report for nothing, and there can be hundreds of them.
    it "leaves alone a session nobody has touched for more than a week" do
      claude_session("this-week")
      old = claude_session("last-month")
      File.utime(Time.now - 8 * 86_400, Time.now - 8 * 86_400, old)

      expect(run("catch-up").usage.map { |report| report["external_id"] }).to eq(%w[this-week])
    end

    it "sends nothing for a session with no tokens in it, and says so" do
      write(File.join(home, ".claude/projects/-Users-sam-app/empty.jsonl"), lines({ type: "user", message: { content: "Hello" } }))

      caught_up = run("catch-up")

      expect(caught_up.posts).to be_empty
      expect(caught_up.said).to include("Nothing to send")
    end

    it "waits and sends a report again when the app has had too many" do
      claude_session("session-1")

      caught_up = run("catch-up", answers: [ "429 Too Many Requests" ])

      expect(caught_up.usage.map { |report| report["external_id"] }).to eq(%w[session-1 session-1])
      expect(caught_up.said).to include("Sent Claude Code 1.")
    end

    # A hook stays quiet whatever happens. This was asked for by somebody
    # who is waiting to hear, so it fails where they can see it.
    it "stops and says so when the app will not take a report" do
      claude_session("session-1")
      claude_session("session-2")

      caught_up = run("catch-up", answers: [ "401 Unauthorized" ])

      expect(caught_up.posts.size).to eq(1)
      expect(caught_up.said).to include("would not take it (401)")
      expect(caught_up.status).not_to be_success
    end

    it "says so, and sends nothing, when the hook has no token" do
      claude_session("session-1")

      caught_up = run("catch-up", env: { "MULTITASKING_TOKEN" => "" })

      expect(caught_up.posts).to be_empty
      expect(caught_up.said).to include("No token")
      expect(caught_up.status).not_to be_success
    end

    it "says so when there is nothing on the machine to send" do
      caught_up = run("catch-up")

      expect(caught_up.posts).to be_empty
      expect(caught_up.said).to include("No sessions from the last 7 days")
    end
  end
end
