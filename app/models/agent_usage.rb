# frozen_string_literal: true

# The tokens one person's agent session used on one day.
#
# Counted by the hook from the agent's own transcript and sent as the day's
# total so far, so a second report of the same day overwrites the first and
# never adds to it. A session that runs past midnight has a row a day.
#
# Fresh tokens and cached ones are kept apart. An agent re-reads its whole
# conversation from cache on every step, so cached reads run to tens of
# millions and would drown the number that says how much work was asked for.
#
# Written only by Agents::RecordUsage, never edited.
# == Schema Information
#
# Table name: agent_usages
#
#  id            :bigint           not null, primary key
#  agent         :string           not null
#  cached_tokens :bigint           default(0), not null
#  day           :date             not null
#  input_tokens  :bigint           default(0), not null
#  output_tokens :bigint           default(0), not null
#  created_at    :datetime         not null
#  updated_at    :datetime         not null
#  external_id   :string           not null
#  membership_id :bigint           not null
#  team_id       :bigint           not null
#
# Indexes
#
#  idx_on_membership_id_agent_external_id_day_294baf2f80  (membership_id,agent,external_id,day) UNIQUE
#  index_agent_usages_on_team_id                          (team_id)
#  index_agent_usages_on_team_id_and_day                  (team_id,day)
#
# Foreign Keys
#
#  fk_rails_...  (membership_id => memberships.id)
#  fk_rails_...  (team_id => teams.id)
#
class AgentUsage < ApplicationRecord
  include TenantScoped

  # How far back "this week" reaches: today and the six days before it.
  WEEK = 7

  belongs_to :membership

  validates :agent, inclusion: { in: Task::AGENTS }
  validates :external_id, :day, presence: true
  validates :input_tokens, :cached_tokens, :output_tokens,
            numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  scope :this_week, -> { where(day: (Date.current - (WEEK - 1))..) }

  # Fresh tokens read and written, by person and agent: what the usage page
  # lists beside each limit. Cached reads are left out, for the reason above.
  def self.tokens_by_agent = group(:membership_id, :agent).sum("input_tokens + output_tokens")
end
