# Lets teaching staff publish consultation times and students book one,
# for example to have the conversation a "Discuss" status needs.
class CreateConsultationSlots < ActiveRecord::Migration[8.0]
  def change
    create_table :consultation_slots do |t|
      t.references :unit, null: false, index: true
      t.references :tutor, null: false, index: true # the user who runs the consultation
      t.datetime :starts_at, null: false
      t.datetime :ends_at, null: false
      t.integer :capacity, null: false, default: 1 # how many students can book it
      t.string :location, limit: 255 # room or meeting link

      t.timestamps
    end

    add_index :consultation_slots, [:unit_id, :starts_at]

    create_table :consultation_bookings do |t|
      t.references :consultation_slot, null: false, index: true
      t.references :project, null: false, index: true
      t.references :task, null: true, index: true # the task the student wants to discuss, if any
      t.string :note, limit: 200

      t.timestamps
    end

    add_index :consultation_bookings, [:consultation_slot_id, :project_id], unique: true,
                                                                            name: 'index_consultation_bookings_on_slot_and_project'
  end
end
