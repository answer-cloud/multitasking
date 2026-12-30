# frozen_string_literal: true

# How much of their agents' weekly limits each person has used, and the tokens
# behind it: who is about to run out, and who has room to take more on.
#
# Nothing here is measured by us. It is what each person's hook last reported
# (Inbox::UsagesController), so somebody whose hook is not set up, or is an old
# one, is simply not on the page yet.
class UsageController < ApplicationController
  def index
    @memberships = policy_scope(scoped_memberships.ordered.includes(:user), policy_scope_class: AgentUsagePolicy::PeopleScope)
    @limits = policy_scope(scoped_limits).group_by { |limit| [ limit.membership_id, limit.agent ] }
    @tokens = policy_scope(scoped_usages).this_week.tokens_by_agent
    @counted = policy_scope(scoped_usages).group(:membership_id, :agent).maximum(:updated_at)
    @everybody = policy(AgentUsage).index_everybody?
  end

  private

  # The lines that matter.
  def scoped_memberships = current_team.memberships
  def scoped_limits = current_team.agent_limits
  def scoped_usages = current_team.agent_usages
end
