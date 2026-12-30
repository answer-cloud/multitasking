# frozen_string_literal: true

require "rails_helper"

RSpec.describe DailySummary do
  let(:team) { create(:team) }

  def written(day:, team: self.team, **usage)
    create(:daily_summary, team: team, day: day, **usage)
  end

  describe "spend" do
    it "adds up the summaries, the tokens and the dollars at each model's own price" do
      written(day: Date.new(2026, 12, 1), claude_model: "claude-opus-5-5", input_tokens: 1_000_000, output_tokens: 100_000)
      written(day: Date.new(2026, 12, 2), claude_model: "claude-opus-5", input_tokens: 200_000, output_tokens: 50_000)

      spend = team.daily_summaries.spend

      expect(spend).to have_attributes(summaries: 2, input_tokens: 1_200_000, output_tokens: 150_000)
      # $4 + $2 on Opus 5.5, then $1 + $1.25 on Opus 5.
      expect(spend.dollars).to be_within(0.001).of(8.25)
    end

    # They were written before the numbers were kept. Counting them as free
    # summaries would understate what one costs.
    it "leaves out summaries with no numbers, rather than counting them as free" do
      written(day: Date.new(2026, 12, 1))
      written(day: Date.new(2026, 12, 2), claude_model: "claude-opus-5-5", input_tokens: 500, output_tokens: 100)

      expect(team.daily_summaries.spend).to have_attributes(summaries: 1, input_tokens: 500, output_tokens: 100)
    end

    it "counts only the summaries it is asked about, never another team's" do
      written(day: Date.new(2026, 12, 1), claude_model: "claude-opus-5-5", input_tokens: 500, output_tokens: 100)
      written(day: Date.new(2026, 12, 1), team: create(:team), claude_model: "claude-opus-5-5", input_tokens: 9_000, output_tokens: 9_000)

      expect(team.daily_summaries.spend).to have_attributes(summaries: 1, input_tokens: 500, output_tokens: 100)
    end

    it "is nothing at all when nothing was written" do
      expect(team.daily_summaries.spend).to have_attributes(summaries: 0, input_tokens: 0, output_tokens: 0, dollars: 0.0)
    end

    # A model missing from the table is priced at nothing, and the estimate
    # would quietly read low. This fails the day somebody changes the model
    # and forgets the price.
    it "knows the price of the model the summaries are written by" do
      expect(described_class::RATES).to include(Summaries::SummarizeDay::MODEL.to_s)
    end
  end
end
