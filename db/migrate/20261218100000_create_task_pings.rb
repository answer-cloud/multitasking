# frozen_string_literal: true

class CreateTaskPings < ActiveRecord::Migration[8.1]
  def change
    create_table :task_pings do |t|
      t.references :team, null: false, foreign_key: true
      t.references :task, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.datetime :created_at, null: false
    end

    # The tally asks for a set of tasks' pings over a stretch of time.
    add_index :task_pings, %i[task_id created_at]
  end
end
