# v2: a project's « Transferts d'e-mails » (v1 `inboxes#show`, #47 / ISC-21)
# and the reader of one forwarded e-mail (v1 `inbox_forwards#show`), for the
# React app.
#
# No access rule is rewritten here:
#   · the project arrives already resolved in `Project.openable_by` of ITS hub;
#   · the recording is read through `Recording.openable_by`, in that project,
#     out of the trash, like v1 `visible_recording!`;
#   · a tool kind the hub has switched off answers 404, as in v1
#     (`tool_disabled_dans_le_hub?`).
#
# Bodies come out as HTML rendered by ActionText (its sanitizer), the only HTML
# the React app injects (`FilDuRecording#html`).
class ProjectInbox
  include FilDuRecording

  SNIPPET_LENGTH = 120

  attr_reader :user, :project, :hub

  def initialize(user, project, hub)
    @user = user
    @project = project
    @hub = hub
  end

  # GET my/projects/:project_id/inboxes/:id
  def inbox_json(id)
    inbox = find!("Inbox", id)
    forwards = inbox.children.where(recordable_type: "InboxForward").where.not(status: "trashed")
                    .includes(:creator, recordable: :rich_text_body).order(created_at: :desc).to_a
    counts = Recording.where(parent_id: forwards.map(&:id), recordable_type: "Comment", status: "active").group(:parent_id).count
    {
      project: project_json,
      inbox: { id: inbox.id, title: inbox.title, address: inbox.recordable.inbound_address },
      forwards: forwards.map { |f| forward_line(f, counts[f.id].to_i) }
    }
  end

  # GET my/projects/:project_id/inbox_forwards/:id
  def forward_json(id)
    forward = find!("InboxForward", id)
    email = forward.recordable
    inbox = forward.parent
    writable = project.writable_by?(user)
    {
      project: project_json,
      inbox: inbox && { id: inbox.id, title: inbox.title },
      forward: {
        id: forward.id,
        title: forward.title,
        status: forward.status,
        forwarded_by: personne(forward.creator),
        from_name: email.from_name.presence,
        from_email: email.from_email.presence,
        created_at: forward.created_at.iso8601,
        body_html: html(email.body, "h1" => "h2"),
        attachments: email.attachments.map do |a|
          { id: a.id, name: a.filename.to_s, size: a.byte_size,
            url: Rails.application.routes.url_helpers.rails_blob_path(a, disposition: "attachment", only_path: true) }
        end
      },
      # « Répondre à … » is offered only when the sender is known: without an
      # address there is no one to answer (`Recording#reply_comment_under_forward`).
      can_reply: writable && email.from_email.present?,
      **fil(forward, user)
    }
  end

  # The recording the reader marks read (v1 `forward.mark_read!`).
  def forward!(id) = find!("InboxForward", id)

  private

  def find!(type, id)
    recording = Recording.openable_by(user, hub).where(bucket: project, recordable_type: type)
                         .where.not(status: "trashed").includes(:creator).find(id)
    raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(hub).include?(recording.tool_kind)

    recording
  end

  def project_json
    { id: project.id, name: project.name, hub_id: project.hub_id, archived: project.status == "archived", writable: project.writable_by?(user) }
  end

  def forward_line(recording, comments_count)
    email = recording.recordable
    {
      id: recording.id,
      title: recording.title,
      from: email.from_name.presence || email.from_email.presence,
      created_at: recording.created_at.iso8601,
      snippet: email.body.to_plain_text.squish.truncate(SNIPPET_LENGTH),
      forwarded_by: recording.creator&.display_name,
      comments_count: comments_count
    }
  end
end
