# frozen_string_literal: true

# Who sees a list of the hub's « Tâches » section: every active member (no
# group), or the members of some groups (`TodolistGroupGrant`), with whoever
# created it and the person responsible for it.
#
# Whoever loses access to the list loses what it had put in front of them: the
# subscriptions and notifications under it, and the to-dos they were assigned
# (a to-do nobody can open would stay in « Mes tâches »).
class TodolistAudience
  class WouldLockYouOut < StandardError; end

  # Sets the groups. `actor` must still see the list afterwards.
  def self.apply_all!(recording, groups, actor:)
    Recording.transaction do
      ids = groups.map(&:id)
      TodolistGroupGrant.where(recording_id: recording.id).where.not(group_id: ids).delete_all
      ids.each { |gid| TodolistGroupGrant.find_or_create_by!(recording_id: recording.id, group_id: gid) }
      raise WouldLockYouOut unless LibraryAccess.open_carrier?(actor, recording)

      withdraw_from_outsiders!(recording) if ids.any?
    end
  end

  # What is under the list and belongs to someone who cannot open it any more.
  def self.withdraw_from_outsiders!(recording)
    allowed = LibraryAccess.carrier_audience(recording).pluck(:id)
    under = LibraryAccess.subtree_ids(recording.id)
    Subscription.where(subscribable_type: "Recording", subscribable_id: under).where.not(user_id: allowed).delete_all
    Notification.where(recording_id: under).where.not(recipient_id: allowed).delete_all
    todos = Recording.where(id: under, recordable_type: "Todo").select(:recordable_id)
    TodoAssignment.where(todo_id: todos).where.not(user_id: allowed).destroy_all
    TodoCompletionWatcher.where(todo_id: todos).where.not(user_id: allowed).destroy_all
  end

  # Carries the restriction of a list over to another recording of the section
  # (a copy, or a group that becomes a list): what was kept stays kept.
  def self.copy!(source, target)
    return unless source&.bucket.is_a?(Library) && target.bucket == source.bucket

    TodolistGroupGrant.where(recording_id: source.id).pluck(:group_id).each do |gid|
      TodolistGroupGrant.find_or_create_by!(recording_id: target.id, group_id: gid)
    end
  end

  def self.groups_by_list(ids)
    TodolistGroupGrant.where(recording_id: ids).includes(:group).group_by(&:recording_id)
                      .transform_values { |grants| grants.map { { id: _1.group_id, name: _1.group.name } }.sort_by { |g| g[:name].to_s.downcase } }
  end
end
