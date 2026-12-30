# frozen_string_literal: true

# How much of their plan's allowance somebody has used, as their agent last
# said: one row for each window the agent counts in. Claude Code counts five
# hours and seven days; Codex a week, and on some plans five hours as well.
# Antigravity says nothing, so it has none.
#
# It is the agent's word at `reported_at`, not a live reading. Nothing arrives
# while somebody is not using the agent, so a window that has reset since is
# shown as unused — which it is, or a report would have come in.
#
# Written only by Agents::RecordUsage, never edited.
# == Schema Information
#
# Table name: agent_limits
#
#  id             :bigint           not null, primary key
#  agent          :string           not null
#  plan           :string
#  reminded_at    :datetime
#  reported_at    :datetime         not null
#  resets_at      :datetime
#  used_percent   :decimal(5, 2)    not null
#  window_minutes :integer          not null
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#  membership_id  :bigint           not null
#  team_id        :bigint           not null
#
# Indexes
#
#  idx_on_membership_id_agent_window_minutes_7febbf3f0b  (membership_id,agent,window_minutes) UNIQUE
#  index_agent_limits_on_team_id                         (team_id)
#
# Foreign Keys
#
#  fk_rails_...  (membership_id => memberships.id)
#  fk_rails_...  (team_id => teams.id)
#
class AgentLimit < ApplicationRecord
  include TenantScoped

  WEEK = 7.days.in_minutes.to_i

  belongs_to :membership

  validates :agent, inclusion: { in: Task::AGENTS }
  validates :window_minutes, numericality: { only_integer: true, greater_than: 0 }
  validates :used_percent, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 100 }
  validates :reported_at, presence: true

  # A day's warning: long enough to use what is left, close enough to matter.
  REMIND_AHEAD = 24.hours

  scope :weekly, -> { where(window_minutes: WEEK) }

  # Weekly limits that start again within the day, whose owner has not been
  # told so in this window. The window is measured back from the reset and
  # not matched to it exactly, so an agent that gives the reset a few seconds
  # differently each time still gets its owner one email.
  scope :due_a_reminder, -> {
    weekly.where(resets_at: Time.current..REMIND_AHEAD.from_now)
          .where("reminded_at IS NULL OR reminded_at < resets_at - make_interval(mins => window_minutes)")
  }

  def weekly? = window_minutes == WEEK

  # The window this was counted in is over, and nothing has been said about
  # the new one.
  def lapsed? = resets_at.present? && resets_at.past?

  def used = lapsed? ? 0 : used_percent
  def left = 100 - used
end
