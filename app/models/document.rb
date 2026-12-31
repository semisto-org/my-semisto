class Document < ApplicationRecord
  include Recordable
  include SafeRichAttachments # corps riche : pièces triées à l'écriture, v1 comprise
  include BodyMentions # #786 — citer quelqu'un dans le corps le prévient, abonné ou non
  include HasVoiceNote # note vocale (#110, parité 1056 — « partout où l'on tape »)
  has_rich_text :body
  has_many :document_versions, dependent: :destroy

  # ── Parité interface ↔ API (2026-10-05) ─────────────────────────────────────
  #
  # Publier et réviser un document vivaient dans `DocumentsController` : l'API
  # polymorphe composait un Document sans prévenir personne, et le corrigeait
  # sans garder la version d'avant. Les deux gestes descendent ici, et l'écran
  # comme le jeton les appellent.

  # ISC-147/148 — « Publier ce document » dans un coffre : composer, s'abonner,
  # tracer, puis le choix « qui est prévenu » (`PostNotification`). Le bloc sert
  # à l'écran pour poser la note vocale AVANT la notification, comme avant.
  def self.post!(vault, creator:, title:, body:, notify: nil, notify_user_ids: nil)
    recording = Recording.compose!(bucket: vault.bucket, creator: creator, parent: vault,
                                   recordable: new, title: title)
    recording.recordable.update!(body: body)
    yield recording if block_given?
    recording.subscribe!(creator)
    recording.record_event!(actor: creator, action: "created")
    PostNotification.call(recording, actor: creator, kind: "document", mode: notify, user_ids: notify_user_ids)
    recording
  end

  # La version d'AVANT, gardée avant toute réécriture du corps. Un corps vide
  # n'a rien à garder.
  def snapshot_version!(author)
    document_versions.create!(author: author, body: body.to_s) if body.present?
  end

  # Corriger un document : la version d'avant, le titre s'il est donné, le corps,
  # puis la trace « updated ». Le bloc sert à l'écran pour la note vocale.
  def revised!(author:, title:, body:)
    snapshot_version!(author)
    recording.update!(title: title) if title.present?
    update!(body: body)
    yield if block_given?
    recording.record_event!(actor: author, action: "updated")
    recording
  end
end
