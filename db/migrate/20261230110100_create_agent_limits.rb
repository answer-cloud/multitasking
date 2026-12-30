# frozen_string_literal: true

# How much of a plan's allowance one person has used, as their agent last
# reported it: one row for each window the agent counts in — five hours, a
# week. Overwritten by each report, so it is the latest word and no history.
class CreateAgentLimits < ActiveRecord::Migration[8.1]
  def change
    create_table :agent_limits do |t|
      t.references :team, null: false, foreign_key: true
      t.references :membership, null: false, index: false, foreign_key: true
      t.string :agent, null: false
      t.integer :window_minutes, null: false
      t.decimal :used_percent, precision: 5, scale: 2, null: false
      t.datetime :resets_at
      t.string :plan
      t.datetime :reported_at, null: false
      t.timestamps
    end

    add_index :agent_limits, %i[membership_id agent window_minutes], unique: true
  end
end
