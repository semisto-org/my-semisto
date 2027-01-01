# frozen_string_literal: true

# Writing a list of the hub's « Tâches » section: what makes it a mini-project
# (objective, responsible person, end date), the groups it is kept to, and its
# files. Only the keys that are present move; everything or nothing.
#
# Title and description of an existing list keep their own door
# (`PATCH /todolists/{id}`), shared with the projects.
class HubTodolist
  class Refused < StandardError
    attr_reader :code, :field

    def initialize(code, field = nil)
      @code = code
      @field = field
      super(code)
    end
  end

  def self.create!(library, actor:, title:, attrs: {})
    title = title.to_s.squish
    raise Refused.new("title_required", "title") if title.blank?

    Recording.transaction do
      list = Todolist.add_to!(library.ensure_todoset!(actor), creator: actor, title: title)
      new(list, actor: actor).update!(attrs)
    end
  end

  def initialize(recording, actor:)
    @recording = recording
    @actor = actor
  end

  def update!(attrs)
    attrs = attrs.to_h.with_indifferent_access
    list = @recording.recordable
    former = list.responsible_id
    Recording.transaction do
      fields = {}
      fields[:mini_project] = ActiveModel::Type::Boolean.new.cast(attrs[:mini_project]) || false if attrs.key?(:mini_project)
      fields[:objective] = attrs[:objective] if attrs.key?(:objective)
      fields[:ends_on] = date(attrs[:ends_on]) if attrs.key?(:ends_on)
      fields[:responsible] = person(attrs[:responsible_id]) if attrs.key?(:responsible_id)
      list.update!(fields) if fields.any?
      hand_over(list, former) if list.responsible_id != former
      TodolistAudience.apply_all!(@recording, MessageAudience.groups(@recording.bucket.hub, attrs[:group_ids]), actor: @actor) if attrs.key?(:group_ids)
    end
    @recording
  end

  def add_files!(signed_ids)
    ids = Array(signed_ids).compact_blank
    raise Refused.new("files_required", "signed_ids") if ids.empty?

    list = @recording.recordable
    raise Refused.new("too_many_files", "signed_ids") if list.files.count + ids.size > Todolist::MAX_FILES

    blobs = ids.map { ApiDirectUpload.blob_for!(_1, user: @actor, hub: @recording.bucket.hub) }
    list.files.attach(blobs)
    @recording
  end

  def remove_file!(id)
    @recording.recordable.files.attachments.find(id).purge_later
    @recording
  end

  private

  def date(value)
    return nil if value.blank?

    Date.iso8601(value.to_s)
  rescue Date::Error
    raise Refused.new("invalid_date", "ends_on")
  end

  def person(id)
    return nil if id.blank?

    LibraryAccess.active_members(@recording.bucket.hub).find_by(id: id) || raise(Refused.new("unknown_person", "responsible_id"))
  end

  # Whoever becomes responsible follows the list and hears about it once;
  # whoever no longer is loses a restricted list they saw only for that reason.
  def hand_over(list, former)
    if list.responsible
      @recording.subscribe!(list.responsible)
      @recording.notify!(kind: "assignment", actor: @actor, recipients: [ list.responsible ] - [ @actor ])
    end
    return if former.nil? || LibraryAccess.restricted_carrier(@recording).nil?
    raise TodolistAudience::WouldLockYouOut unless LibraryAccess.open_carrier?(@actor, @recording)

    TodolistAudience.withdraw_from_outsiders!(@recording)
  end
end
