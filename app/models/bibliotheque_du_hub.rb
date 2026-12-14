# frozen_string_literal: true

# Liste et sérialisation de la Bibliothèque d'un hub pour l'API v2.
class BibliothequeDuHub
  include FilDuRecording

  THUMBNAIL = { resize_to_fill: [ 176, 176 ], saver: { quality: 80 } }.freeze

  attr_reader :hub, :user, :library

  def initialize(user, hub)
    @user = user
    @hub = hub
    @library = Library.ensure_for!(hub, creator: user)
    raise ActiveRecord::RecordNotFound if @library.nil?
  end

  def dossier!(id = nil)
    return library.root_recording if id.blank?

    dossier = Recording.where(bucket: library, recordable_type: "Vault").where.not(status: "trashed").find(id)
    raise ActiveRecord::RecordNotFound unless Bibliotheque.peut_voir_dossier?(user, dossier)

    dossier
  end

  def element!(id, types:)
    recording = Recording.where(bucket: library, recordable_type: Array(types)).where.not(status: "trashed").find(id)
    raise ActiveRecord::RecordNotFound unless Bibliotheque.peut_voir?(user, recording)

    recording
  end

  def enfants(dossier)
    VaultOrdering.apply(dossier.children.active).select { |r| Bibliotheque.peut_voir?(user, r) }
  end

  def as_json_dossier(dossier)
    {
      id: dossier.id,
      title: dossier.title,
      root: dossier.id == library.root_recording_id,
      writable: Bibliotheque.peut_ecrire?(user, dossier),
      groups: VaultGroupGrant.where(recording_id: dossier.id).includes(:group).map { |g|
        { id: g.group_id, name: g.group.name }
      },
      breadcrumb: fil_dariane(dossier),
      items: enfants(dossier).map { |r| as_json_item(r) }
    }
  end

  def as_json_item(recording)
    base = {
      id: recording.id,
      title: recording.title,
      type: recording.recordable_type.underscore,
      created_at: recording.created_at.iso8601,
      updated_at: recording.updated_at.iso8601
    }
    case recording.recordable_type
    when "Vault"
      base.merge(color: recording.recordable.color, restricted: VaultGroupGrant.exists?(recording_id: recording.id))
    when "Upload"
      base.merge(file: fichier_json(recording.recordable))
    when "CloudLink"
      link = recording.recordable
      base.merge(url: link.url, service: link.service.presence || CloudLink.detect_service(link.url))
    when "Document"
      base.merge(excerpt: recording.recordable.body&.to_plain_text.to_s.truncate(160))
    else
      base
    end
  end

  def as_json_document(recording)
    doc = recording.recordable
    {
      id: recording.id,
      # Recordable id for CollabDocChannel (subject_type: "Document").
      subject_id: doc.id,
      title: recording.title,
      body_html: doc.body&.body&.to_s,
      updated_at: recording.updated_at.iso8601,
      writable: Bibliotheque.peut_ecrire?(user, recording),
      parent_id: recording.parent_id,
      comments_closed: recording.comments_closed_at.present?,
      **fil(recording, user)
    }
  end

  def as_json_upload(recording)
    upload = recording.recordable
    {
      id: recording.id,
      title: recording.title,
      caption: upload.caption,
      file: fichier_json(upload),
      writable: Bibliotheque.peut_ecrire?(user, recording),
      parent_id: recording.parent_id,
      comments_closed: recording.comments_closed_at.present?,
      **fil(recording, user)
    }
  end

  def as_json_cloud_link(recording)
    link = recording.recordable
    {
      id: recording.id,
      title: recording.title,
      url: link.url,
      service: link.service.presence || CloudLink.detect_service(link.url),
      notes_html: link.notes&.body&.to_s,
      writable: Bibliotheque.peut_ecrire?(user, recording),
      parent_id: recording.parent_id,
      comments_closed: recording.comments_closed_at.present?,
      **fil(recording, user)
    }
  end

  private

  def fil_dariane(dossier)
    chain = []
    courant = dossier
    while courant
      chain.unshift({ id: courant.id, title: courant.title })
      break if courant.id == library.root_recording_id
      courant = courant.parent
    end
    chain
  end

  def fichier_json(upload)
    return nil unless upload.file.attached?

    blob = upload.file.blob
    charge = FileDownload.payload(blob)
    options = ActiveStorage::Current.url_options
    preview = if options.present?
                Rails.application.routes.url_helpers.rails_blob_url(
                  blob, expires_at: Time.zone.parse(charge[:expires_at]), disposition: "inline", **options
                )
    end
    thumb = vignette_url(upload.file)
    charge.merge(preview_url: preview, thumbnail_url: thumb, content_type: blob.content_type)
  end

  def vignette_url(attachment)
    return nil unless attachment.attached? && attachment.representable?
    return nil unless attachment.blob.service.exist?(attachment.blob.key)

    options = ActiveStorage::Current.url_options
    return nil if options.blank?

    Rails.application.routes.url_helpers.rails_representation_url(
      attachment.representation(THUMBNAIL), **options
    )
  rescue StandardError
    nil
  end
end
