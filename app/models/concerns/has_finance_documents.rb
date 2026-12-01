# #389 — une pièce comptable (dépense, recette) porte PLUSIEURS justificatifs
# (facture + preuve de paiement + avoir…), comme le legacy le permettait. On passe
# donc de `has_one_attached :document` à `has_many_attached :documents`.
#
# `document` (singulier) reste lisible : l'API, les serializers et les imports
# externes s'appuient dessus. Il renvoie une FAÇADE sur la première pièce, qui
# expose le sous-ensemble de l'API `has_one_attached` réellement utilisé
# (`attached?`, `attach`, `purge`, + délégation à l'attachment pour `filename`,
# `content_type`, `image?`…). Écrire `record.document = file` AJOUTE une pièce.
module HasFinanceDocuments
  extend ActiveSupport::Concern

  # Ordre d'affichage des justificatifs = ORDRE D'AJOUT (#1131). Ce n'est pas un
  # détail cosmétique : l'écran des dépenses numérote les pièces (« Pièce 1 »,
  # « Pièce 2 »), la liste ouvre LA PREMIÈRE d'un clic, et la façade `document`
  # (singulier) — celle que lisent l'API, les serializers et les imports — rend
  # elle aussi la première. « Première » n'a de sens que si l'ordre est garanti.
  #
  # ActiveStorage ne le garantit pas : son `has_many :…_attachments` est déclaré
  # SANS `order` (activestorage `lib/active_storage/attached/model.rb`), donc
  # PostgreSQL rend les lignes dans l'ordre qui l'arrange — stable par hasard sur
  # une petite table, changeant dès que le plan change. D'où la redéclaration de
  # l'association avec un `order(:id)` explicite : la séquence des attachments
  # est monotone, l'ordre des id EST l'ordre d'ajout. On garde le reste de la
  # déclaration d'origine à l'identique (`where(name:)`, `as: :record`,
  # `dependent: :destroy`) — seul le tri est ajouté. `documents_blobs` est
  # redéclarée dans la foulée parce qu'une `has_many :through` doit être définie
  # APRÈS l'association qu'elle traverse (ActiveRecord::HasManyThroughOrderError).
  included do
    has_many_attached :documents
    has_many :documents_attachments, -> { where(name: "documents").order(:id) },
             as: :record, class_name: "ActiveStorage::Attachment",
             inverse_of: :record, dependent: :destroy
    has_many :documents_blobs, through: :documents_attachments,
             class_name: "ActiveStorage::Blob", source: :blob
  end

  # Façade de compat mono-pièce. Volontairement minimale : elle ne réimplémente
  # pas ActiveStorage, elle délègue à l'attachment courant (nil-safe pour les
  # deux seuls appels qui doivent marcher sans pièce : `attached?` et `attach`).
  class SingleDocumentProxy
    def initialize(record)
      @record = record
    end

    def attachment = @record.documents.attachments.first
    def attached? = attachment.present?
    def attach(*args) = @record.documents.attach(*args)
    def purge = attachment&.purge
    def purge_later = attachment&.purge_later
    def blob = attachment&.blob
    # Pour `rails_blob_path(record.document)` : polymorphic_path passe par to_model.
    def to_model = attachment

    def respond_to_missing?(name, include_private = false)
      attachment.respond_to?(name, include_private) || super
    end

    def method_missing(name, ...)
      target = attachment
      return super if target.nil?
      target.public_send(name, ...)
    end
  end

  def document = SingleDocumentProxy.new(self)

  # Compat en ÉCRITURE : `record.document = file` ajoute la pièce à la collection
  # (le formulaire web, lui, poste `documents[]`).
  def document=(file)
    documents.attach(file) if file.present?
  end

  def documents_attached? = documents.attached?
end
