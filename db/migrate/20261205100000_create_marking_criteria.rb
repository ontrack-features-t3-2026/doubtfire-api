# Marking criteria (rubric) for a task.
#
# - task_definitions.marking_criteria_enabled: the convenor's on/off switch.
# - marking_criteria: the criteria the convenor writes for a task.
# - marking_criterion_results: the level a tutor gives one student's task
#   for one criterion. One current result per task and criterion.
class CreateMarkingCriteria < ActiveRecord::Migration[8.0]
  def change
    add_column :task_definitions, :marking_criteria_enabled, :boolean, null: false, default: false

    create_table :marking_criteria do |t|
      t.references :task_definition, null: false
      t.string :title, null: false
      t.string :description, limit: 1024
      t.integer :position, null: false, default: 0
      t.timestamps
    end

    create_table :marking_criterion_results do |t|
      t.references :task, null: false
      t.references :marking_criterion, null: false
      t.integer :level, null: false
      t.references :assessor, null: true
      t.timestamps
    end

    add_index :marking_criterion_results, [:task_id, :marking_criterion_id], unique: true,
              name: 'index_marking_criterion_results_on_task_and_criterion'
  end
end
