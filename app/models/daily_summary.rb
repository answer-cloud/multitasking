# frozen_string_literal: true

# A few sentences, written by Claude, on what a team got done in one day.
#
# Written once each evening by Summaries::SummarizeDay and never rewritten, so
# what the done pile shows for a day stays what it said that night. One per
# team per day: the unique index is what makes the evening job safe to run
# twice.
# == Schema Information
#
# Table name: daily_summaries
#
#  id            :bigint           not null, primary key
#  body          :text             not null
#  claude_model  :string
#  day           :date             not null
#  input_tokens  :integer
#  output_tokens :integer
#  task_count    :integer          not null
#  created_at    :datetime         not null
#  updated_at    :datetime         not null
#  team_id       :bigint           not null
#
# Indexes
#
#  index_daily_summaries_on_team_id          (team_id)
#  index_daily_summaries_on_team_id_and_day  (team_id,day) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (team_id => teams.id)
#
class DailySummary < ApplicationRecord
  include TenantScoped

  # Dollars per million tokens, read then written — Anthropic's list prices on
  # 30 December 2026. A model missing from here is still counted in tokens but
  # priced at nothing, so add the new one when Summaries::SummarizeDay::MODEL
  # changes. The older two are here because a fallback may answer instead.
  RATES = {
    "claude-opus-5-5" => [ 4, 20 ],
    "claude-opus-5" => [ 5, 25 ],
    "claude-opus-4-8" => [ 5, 25 ]
  }.freeze

  Spend = Data.define(:summaries, :input_tokens, :output_tokens, :dollars)

  validates :day, presence: true, uniqueness: { scope: :team_id }
  validates :body, presence: true
  validates :task_count, numericality: { only_integer: true, greater_than: 0 }
  validates :input_tokens, :output_tokens, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true

  # Written since the tokens were kept. Older summaries have no numbers, and
  # counting them as free would make the average look cheaper than it is.
  scope :metered, -> { where.not(input_tokens: nil) }

  # What a set of summaries cost to write. The tokens are what the API
  # reported; the dollars are an estimate at list price, and the invoice in
  # the Anthropic Console is the real figure.
  def self.spend
    read = metered.group(:claude_model).sum(:input_tokens)
    written = metered.group(:claude_model).sum(:output_tokens)
    dollars = RATES.sum { |model, (input, output)| read.fetch(model, 0) * input + written.fetch(model, 0) * output } / 1_000_000.0

    Spend.new(summaries: metered.count, input_tokens: read.values.sum, output_tokens: written.values.sum, dollars: dollars)
  end
end
