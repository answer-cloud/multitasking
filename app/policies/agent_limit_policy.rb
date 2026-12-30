# frozen_string_literal: true

# Somebody's limits are theirs in the same way their tokens are, and are read
# by the same people. See AgentUsagePolicy.
class AgentLimitPolicy < AgentUsagePolicy
  class Scope < AgentUsagePolicy::Scope
  end
end
