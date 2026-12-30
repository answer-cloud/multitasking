# frozen_string_literal: true

# What an agent used is read-only: Agents::RecordUsage writes it from the
# hook, so there is nothing here to permit.
#
# Admins see the whole team's, because seeing who has room left is the point
# of the page. Anybody else sees their own and nobody else's.
class AgentUsagePolicy < ApplicationPolicy
  def index?   = member?
  def show?    = admin_or_above? || record.membership_id == membership&.id
  def create?  = false
  def update?  = false
  def destroy? = false

  # Whether the page is the team's or only your own, for its wording.
  def index_everybody? = admin_or_above?

  class Scope < ApplicationPolicy::Scope
    def resolve
      return scope.none if membership.nil?
      return scope.all if membership.admin_or_above?

      scope.where(membership: membership)
    end
  end

  # The same rule for the people the page lists, so a member is not shown a
  # roster of colleagues with blanks where their numbers would be.
  class PeopleScope < ApplicationPolicy::Scope
    def resolve
      return scope.none if membership.nil?
      return scope.all if membership.admin_or_above?

      scope.where(id: membership.id)
    end
  end
end
