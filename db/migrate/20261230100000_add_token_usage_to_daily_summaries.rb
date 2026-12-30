# frozen_string_literal: true

# What Claude charged to write the note: the tokens it read and wrote, and the
# model that answered. Left empty on summaries written before this, because
# nobody kept the numbers and the API will not give them again.
class AddTokenUsageToDailySummaries < ActiveRecord::Migration[8.1]
  def change
    add_column :daily_summaries, :input_tokens, :integer
    add_column :daily_summaries, :output_tokens, :integer
    add_column :daily_summaries, :claude_model, :string
  end
end
