# frozen_string_literal: true

# A list of the hub's « Tâches » section kept to one group.
#
# No row on a list = every active member of the hub sees it. One row or more =
# only the members of THOSE groups (active members too), plus whoever created
# the list and the person responsible for it, with its groups, its to-dos and
# their comments. The reading rule lives in `LibraryAccess` (SQL and Ruby).
class TodolistGroupGrant < ApplicationRecord
  belongs_to :recording
  belongs_to :group

  validate :recording_is_hub_list
  validate :same_hub_group

  private

  def recording_is_hub_list
    return if recording&.recordable_type == "Todolist" && recording.bucket.is_a?(Library) && !recording.recordable.loose

    errors.add(:recording, :invalid)
  end

  def same_hub_group
    return if recording.nil? || group.nil?
    return if recording.bucket.respond_to?(:hub_id) && recording.bucket.hub_id == group.hub_id

    errors.add(:group, :invalid)
  end
end
