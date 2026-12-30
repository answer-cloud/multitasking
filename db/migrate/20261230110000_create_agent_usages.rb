# frozen_string_literal: true

# The tokens one person's agent session used on one day, as the hook counted
# them from the agent's own transcript. A session that runs past midnight has
# a row for each day, so a week is a sum of rows and never a guess at where a
# long session's tokens fell.
class CreateAgentUsages < ActiveRecord::Migration[8.1]
  def change
    create_table :agent_usages do |t|
      t.references :team, null: false, foreign_key: true
      t.references :membership, null: false, index: false, foreign_key: true
      t.string :agent, null: false
      t.string :external_id, null: false
      t.date :day, null: false
      # A long Codex thread reads tens of millions of cached tokens by itself.
      t.bigint :input_tokens, null: false, default: 0
      t.bigint :cached_tokens, null: false, default: 0
      t.bigint :output_tokens, null: false, default: 0
      t.timestamps
    end

    # What makes a hook's second report of the same day update the first.
    add_index :agent_usages, %i[membership_id agent external_id day], unique: true
    # The usage page asks for a team's last week.
    add_index :agent_usages, %i[team_id day]
  end
end
