# frozen_string_literal: true

# One more time an agent's hook pinged about a task it had already sent: the
# agent finished another turn, or needs you again.
#
# A session is one task however many turns it runs, and a task counts once
# when it is ticked off. Each of these counts once more, on the day it came
# in, so a long session adds up to the work it was. See Task.done_tally.
#
# Written only by Inbox::TasksController, never edited. The first ping, the
# one that makes the task, is not one: the task's own tick-off counts that.
# == Schema Information
#
# Table name: task_pings
#
#  id         :bigint           not null, primary key
#  created_at :datetime         not null
#  task_id    :bigint           not null
#  team_id    :bigint           not null
#
# Indexes
#
#  index_task_pings_on_task_id_and_created_at  (task_id,created_at)
#  index_task_pings_on_team_id                 (team_id)
#
# Foreign Keys
#
#  fk_rails_...  (task_id => tasks.id) ON DELETE => cascade
#  fk_rails_...  (team_id => teams.id)
#
class TaskPing < ApplicationRecord
  include TenantScoped

  belongs_to :task
end
