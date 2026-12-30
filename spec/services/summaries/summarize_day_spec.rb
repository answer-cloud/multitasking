# frozen_string_literal: true

require "rails_helper"

RSpec.describe Summaries::SummarizeDay do
  include ActiveSupport::Testing::TimeHelpers

  let(:team) { create(:team, time_zone: "Pacific Time (US & Canada)") }
  let(:day) { Date.new(2026, 11, 2) }
  let(:evening) { Time.find_zone("Pacific Time (US & Canada)").local(2026, 11, 2, 21, 0) }
  let(:messages_url) { %r{\Ahttps://api\.anthropic\.com/v1/messages} }

  around { |example| travel_to(evening) { example.run } }

  before { allow(Rails.configuration.x).to receive(:anthropic_api_key).and_return("sk-ant-test") }

  def claude_says(text, stop_reason: "end_turn", model: "claude-opus-5-5", usage: { input_tokens: 10, output_tokens: 20 })
    stub_request(:post, messages_url).to_return(
      status: 200,
      headers: { "Content-Type" => "application/json" },
      body: {
        id: "msg_test", type: "message", role: "assistant", model: model,
        content: [ { type: "text", text: text } ],
        stop_reason: stop_reason, stop_sequence: nil,
        usage: usage
      }.to_json
    )
  end

  def attempt(type, model:, input_tokens:, output_tokens:)
    { type: type, model: model, input_tokens: input_tokens, output_tokens: output_tokens,
      cache_creation: nil, cache_creation_input_tokens: 0, cache_read_input_tokens: 0 }
  end

  def finish(title, at:, project: nil)
    create(:task, team: team, title: title, project: project, completed_at: at)
  end

  describe "writing a day" do
    it "keeps what Claude wrote, with the number of tasks it covered" do
      claude_says("A Storefront day.")
      finish("Send the invoice", at: evening - 3.hours)
      finish("Book the dentist", at: evening - 1.hour)

      summary = described_class.call(team: team, day: day).value

      expect(summary).to have_attributes(day: day, body: "A Storefront day.", task_count: 2, team: team)
    end

    # The note is shown to everybody on the team.
    it "leaves out anything filed under a project kept to admins" do
      claude_says("A quiet day.")
      finish("Send the invoice", at: evening - 3.hours)
      finish("Call the candidate", at: evening - 1.hour, project: create(:project, team: team, admin_only: true))

      summary = described_class.call(team: team, day: day).value

      expect(summary.task_count).to eq(1)
      expect(WebMock).to(have_requested(:post, messages_url).with { |request| request.body.exclude?("Call the candidate") })
    end

    it "cuts the day in the team's zone, not UTC" do
      claude_says("Late one.")
      # 11pm in California is already tomorrow in UTC.
      finish("Late night fix", at: evening + 2.hours)
      # And 1am UTC on the 2nd was still the 1st here.
      finish("Yesterday's", at: Time.utc(2026, 11, 2, 1, 0))

      expect(described_class.call(team: team, day: day).value.task_count).to eq(1)
    end

    it "sends the tasks as fenced data, with their projects, and turns fallbacks on" do
      claude_says("Fine.")
      project = create(:project, team: team, name: "Storefront")
      finish("Send the invoice", at: evening - 2.hours, project: project)

      described_class.call(team: team, day: day)

      expect(WebMock).to(have_requested(:post, messages_url).with { |request|
        body = JSON.parse(request.body)
        body["model"] == "claude-opus-5-5" &&
          body["fallbacks"] == "default" &&
          body.dig("messages", 0, "content").include?("<tasks>\n- [Storefront] Send the invoice (19:00)\n</tasks>")
      })
    end

    it "never reads another team's tasks" do
      claude_says("Fine.")
      finish("Ours", at: evening - 1.hour)
      create(:task, team: create(:team), title: "Theirs", completed_at: evening - 1.hour)

      described_class.call(team: team, day: day)

      expect(WebMock).to(have_requested(:post, messages_url).with { |request| request.body.exclude?("Theirs") })
    end
  end

  describe "what the call cost" do
    it "keeps the tokens Claude read and wrote, and the model that answered" do
      claude_says("A Storefront day.", usage: { input_tokens: 412, output_tokens: 96 })
      finish("Send the invoice", at: evening - 1.hour)

      summary = described_class.call(team: team, day: day).value

      expect(summary).to have_attributes(input_tokens: 412, output_tokens: 96, claude_model: "claude-opus-5-5")
    end

    # The top-level usage is the last model's alone. The first model read the
    # whole prompt before it declined, and that is on the invoice too.
    it "counts every attempt when a fallback answered, not only the last" do
      claude_says("A Storefront day.", model: "claude-opus-5", usage: {
        input_tokens: 420, output_tokens: 96,
        iterations: [
          attempt("message", model: "claude-opus-5-5", input_tokens: 412, output_tokens: 3),
          attempt("fallback_message", model: "claude-opus-5", input_tokens: 420, output_tokens: 96)
        ]
      })
      finish("Send the invoice", at: evening - 1.hour)

      summary = described_class.call(team: team, day: day).value

      expect(summary).to have_attributes(input_tokens: 832, output_tokens: 99, claude_model: "claude-opus-5")
    end
  end

  describe "idempotency" do
    it "writes one summary however many times it runs, and asks Claude once" do
      claude_says("Once.")
      finish("Send the invoice", at: evening - 1.hour)

      2.times { described_class.call(team: team, day: day) }

      expect(team.daily_summaries.count).to eq(1)
      expect(WebMock).to have_requested(:post, messages_url).once
    end
  end

  describe "days it leaves alone" do
    it "makes no call for a day with nothing done" do
      expect(described_class.call(team: team, day: day).value).to eq(:nothing_done)
      expect(WebMock).not_to have_requested(:post, messages_url)
    end

    it "makes no call when no key is configured" do
      allow(Rails.configuration.x).to receive(:anthropic_api_key).and_return(nil)
      finish("Send the invoice", at: evening - 1.hour)

      expect(described_class.call(team: team, day: day).value).to eq(:not_configured)
      expect(WebMock).not_to have_requested(:post, messages_url)
    end

    it "writes nothing when every model declines" do
      claude_says("", stop_reason: "refusal")
      finish("Send the invoice", at: evening - 1.hour)

      expect(described_class.call(team: team, day: day)).to be_failure
      expect(team.daily_summaries).to be_empty
    end

    it "fails, rather than retrying forever, when the key is wrong" do
      stub_request(:post, messages_url).to_return(
        status: 401, headers: { "Content-Type" => "application/json" },
        body: { type: "error", error: { type: "authentication_error", message: "invalid x-api-key" } }.to_json
      )
      finish("Send the invoice", at: evening - 1.hour)

      expect(described_class.call(team: team, day: day)).to be_failure
      expect(team.daily_summaries).to be_empty
    end
  end
end
