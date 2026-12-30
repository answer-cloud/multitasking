# frozen_string_literal: true

require "rails_helper"
require "open3"
require "tmpdir"

# Run the way Claude Code runs it: its own process, the session's JSON on
# stdin, and whatever it prints shown as the status line.
RSpec.describe "script/agent-statusline" do
  let(:home) { Dir.mktmpdir("agent-statusline-home") }
  let(:noted) { File.join(home, ".config/multitasking/claude-limits.json") }
  let(:session) do
    { model: { id: "claude" },
      rate_limits: { five_hour: { used_percentage: 12.4, resets_at: 1_798_660_000 }, seven_day: { used_percentage: 40.2, resets_at: 1_799_000_000 } } }
  end

  before { FileUtils.mkdir_p(File.dirname(noted)) }
  after { FileUtils.remove_entry(home) }

  def status_line(input, *arguments)
    Open3.capture2e({ "HOME" => home }, RbConfig.ruby, Rails.root.join("script/agent-statusline").to_s, *arguments, stdin_data: JSON.generate(input)).first
  end

  it "shows the two limits, and notes them down for the hook with when it heard them" do
    expect(status_line(session).strip).to eq("5h 12% · 7d 40%")

    expect(JSON.parse(File.read(noted))).to include("rate_limits" => JSON.parse(session[:rate_limits].to_json), "at" => be_within(5).of(Time.now.to_i))
  end

  # A session on an API key has no plan to count against. It must not wipe
  # what a subscriber's session in the next window wrote.
  it "leaves the note alone when a session has no limits to give" do
    status_line(session)

    expect { status_line({ model: { id: "claude" } }) }.not_to(change { File.read(noted) })
  end

  it "shows a status line you already had, given the same input, and still takes its note" do
    expect(status_line(session, "/bin/cat")).to eq(JSON.generate(session))
    expect(File).to exist(noted)
  end
end
