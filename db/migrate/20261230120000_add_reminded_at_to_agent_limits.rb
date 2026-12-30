# frozen_string_literal: true

# When its owner was last told this limit is about to reset, so the hourly
# sweep tells them once a week and not once an hour.
class AddRemindedAtToAgentLimits < ActiveRecord::Migration[8.1]
  def change
    add_column :agent_limits, :reminded_at, :datetime
  end
end
