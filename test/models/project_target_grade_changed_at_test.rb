# frozen_string_literal: true

require 'test_helper'

class ProjectTargetGradeChangedAtTest < Minitest::Test
  def teardown
    Project.where(status: @insert_marker).delete_all if @insert_marker
  end

  def test_database_default_supports_old_writers
    inserted_at = Time.current
    @insert_marker = "target-grade-default-regression-#{object_id}"

    # Bypass Project's before_create callback on purpose.
    # rubocop:disable Rails/SkipsModelValidations
    Project.insert_all!(
      [
        {
          status: @insert_marker,
          created_at: inserted_at,
          updated_at: inserted_at
        }
      ]
    )
    # rubocop:enable Rails/SkipsModelValidations

    project = Project.find_by!(status: @insert_marker)
    assert project.target_grade_changed_at
    assert_operator project.target_grade_changed_at, :>=, inserted_at - 1.second
  end

  def test_target_grade_changed_at_has_database_default
    column = Project.columns_hash.fetch('target_grade_changed_at')
    value = column.default_function.to_s.delete(' ')

    assert_match(/\Acurrent_timestamp\(6\)\z/i, value)
    assert_equal false, column.null
  end
end
