# « Ranger une pièce jointe »: a copy of an email's file, in a folder of the
# Bibliothèque or among the documents of a project.
class MailFiling
  class Refused < StandardError; end
  class Gone < StandardError; end
  class TooLarge < StandardError; end

  def initialize(user, hub)
    @user = user
    @hub = hub
  end

  def places
    folders = library ? library.arbre_des_dossiers.map { |f| { value: "folder:#{f[:id]}", name: f[:root] ? nil : [ *f[:path].drop(1), f[:title] ].join(" › "), kind: "library" } } : []
    folders + projects.order(:name).map { |p| { value: "project:#{p.id}", name: p.name, kind: "project" } }
  end

  def file!(attachment, place:)
    vault = vault_at(place)
    bytes = Mailboxes::AttachmentFile.new(attachment).read or raise Gone
    Recording.transaction do
      recording = Recording.compose!(bucket: vault.bucket, creator: @user, parent: vault, recordable: Upload.new, title: attachment.filename)
      recording.recordable.file.attach(io: StringIO.new(bytes), filename: attachment.filename, content_type: attachment.content_type)
      recording.recordable.save!
      recording.record_event!(actor: @user, action: "created")
      recording
    end
  rescue ActiveRecord::RecordInvalid
    raise TooLarge
  end

  private

  def library
    return @library if defined?(@library)

    @library = (BibliothequeDuHub.new(@user, @hub) if Bibliotheque.membre_actif?(@user, @hub))
  end

  def projects
    Project.accessible_to(@user, @hub).active.where(is_template: false, id: Tool.enabled.where(kind: "vault").select(:project_id))
  end

  def vault_at(place)
    kind, id = place.to_s.split(":", 2)
    vault = case kind
    when "folder" then library&.dossier!(id.to_i)&.then { |folder| folder if Bibliotheque.peut_ecrire?(@user, folder) }
    when "project" then projects.find_by(id: id)&.tools&.enabled&.find_by(kind: "vault")&.root_recording
    end
    vault or raise Refused
  end
end
