# frozen_string_literal: true

class SubmissionAnnotation < ApplicationRecord
  ANNOTATION_TYPES = %w[pin highlight].freeze

  belongs_to :task, optional: false
  belongs_to :user, optional: false
  belongs_to :submission_history, optional: true
  has_one :task_comment, as: :commentable, dependent: :destroy

  validates :annotation_type, presence: true, inclusion: { in: ANNOTATION_TYPES }
  validates :submission_version, presence: true
  validates :page_number, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 1 }
  validates :x, presence: true, numericality: { greater_than_or_equal_to: 0.0, less_than_or_equal_to: 1.0 }
  validates :y, presence: true, numericality: { greater_than_or_equal_to: 0.0, less_than_or_equal_to: 1.0 }
  validates :width, numericality: { greater_than_or_equal_to: 0.0, less_than_or_equal_to: 1.0 }, allow_nil: true
  validates :height, numericality: { greater_than_or_equal_to: 0.0, less_than_or_equal_to: 1.0 }, allow_nil: true
  validate :validate_rects_json

  def rects
    return [] if rects_json.blank?

    parsed = JSON.parse(rects_json)
    parsed.is_a?(Array) ? parsed : []
  rescue JSON::ParserError
    []
  end

  def rects=(value)
    if value.nil?
      self.rects_json = nil
    elsif value.is_a?(String)
      self.rects_json = value
    else
      self.rects_json = value.to_json
    end
  end

  def annotation_summary
    {
      id: id,
      annotation_type: annotation_type,
      page_number: page_number,
      x: x,
      y: y,
      width: width,
      height: height,
      rects: rects,
      submission_version: submission_version,
      file_name: file_name,
      selected_text: selected_text,
      color: color
    }
  end

  def serialize
    {
      id: id,
      task_id: task_id,
      user_id: user_id,
      submission_history_id: submission_history_id,
      submission_version: submission_version,
      file_name: file_name,
      annotation_type: annotation_type,
      page_number: page_number,
      x: x,
      y: y,
      width: width,
      height: height,
      rects: rects,
      selected_text: selected_text,
      color: color,
      comment_id: task_comment&.id,
      comment: task_comment&.comment,
      author: {
        id: user.id,
        first_name: user.first_name,
        last_name: user.last_name,
        email: user.email
      },
      created_at: created_at,
      updated_at: updated_at
    }
  end

  private

  def validate_rects_json
    return if rects_json.blank?

    parsed = JSON.parse(rects_json)
    unless parsed.is_a?(Array) && parsed.all? { |r| valid_rect?(r) }
      errors.add(:rects_json, 'must be an array of normalized coordinate rectangles')
    end
  rescue JSON::ParserError
    errors.add(:rects_json, 'must be valid JSON')
  end

  def valid_rect?(rect)
    return false unless rect.is_a?(Hash)

    %w[x y width height].all? do |key|
      val = rect[key]
      val.is_a?(Numeric) && val >= 0.0 && val <= 1.0
    end
  end
end
