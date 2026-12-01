class TodoAssignment < ApplicationRecord
  include Assigning

  belongs_to :todo
  belongs_to :user

  validates :user_id, uniqueness: { scope: :todo_id }

  private

  def assignment_recording = todo.recording

  # Une OCCURRENCE de série copie les assignés de sa série à la naissance —
  # mécanique, la série a déjà prévenu (#601) : silence.
  def notified_assignment? = !todo.instance?
end
