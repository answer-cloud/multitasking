# frozen_string_literal: true

# The phones that hear when a task lands on their owner's list. One row a
# phone: the token Apple gave the iOS app there, and which of Apple's two push
# services issued it. See PushDevice.
class CreatePushDevices < ActiveRecord::Migration[8.1]
  def change
    create_table :push_devices do |t|
      t.references :user, null: false, foreign_key: true
      t.string :token, null: false
      t.string :environment, null: false

      t.timestamps
    end

    add_index :push_devices, :token, unique: true
  end
end
