# 2026-10-23 — UN CARNET : un document PDF écrit par un ou plusieurs membres de
# Semisto (« Patrick propose un carnet sur la greffe »). Les admins du hub le
# déposent, le décrivent et le mettent en ligne ; tous les membres de
# l'association le téléchargent depuis My Semisto (« Carnets »).
#
# Un carnet sans `published_at` est un BROUILLON : les membres ne le voient pas.
# Référentiel hub-scopé (pas un recordable) : il ne vit dans aucun projet.
class Notebook < ApplicationRecord
  self.table_name = "carnets" # the column and table names stay as they were
  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :created_by, class_name: "User", optional: true
  # Phase 2 (2026-10-23) — le membre qui a PROPOSÉ ce carnet depuis My Semisto.
  # Sa proposition suit le circuit éditorial (`Notebook::Editorial`) : un sujet,
  # puis son manuscrit, puis la mise en forme, puis la publication.
  belongs_to :proposed_by, class_name: "Member", optional: true
  include Notebook::Editorial

  has_many :notebook_authors, -> { order(:position, :id) }, inverse_of: :notebook, foreign_key: :carnet_id, dependent: :delete_all
  has_many :authors, through: :notebook_authors, source: :member

  # Les lectures dans la liseuse : les admins y voient si le carnet est lu.
  has_many :reads, class_name: "NotebookRead", inverse_of: :notebook, foreign_key: :carnet_id, dependent: :delete_all
  # Les mercis des lecteurs (0,1 Semos vers les auteurs) ; les transferts, eux,
  # restent dans le registre Semos.
  has_many :thanks, class_name: "NotebookThank", inverse_of: :notebook, foreign_key: :carnet_id, dependent: :delete_all

  has_one_attached :pdf

  # La couverture d'une carte (My Semisto › Carnets) : la première page, au
  # double de sa taille affichée (96×128) pour les écrans denses.
  COVER_VARIANT = { resize_to_fill: [ 192, 256 ], saver: { quality: 80 } }.freeze
  # Michael, 2026-10-23 — « pour tous les descriptifs, toujours, un éditeur wysiwyg ».
  has_rich_text :description

  MAX_PDF_SIZE = 100.megabytes
  EDITABLE_ATTRIBUTES = %i[title description].freeze

  normalizes :title, with: ->(t) { t.to_s.strip }

  validates :title, presence: true, length: { maximum: 200 }
  validate :pdf_present_and_valid

  scope :published, -> { where.not(published_at: nil) }
  scope :drafts,    -> { where(published_at: nil) }
  scope :declined,  -> { where.not(declined_at: nil) }
  scope :not_declined, -> { where(declined_at: nil) }
  # Les propositions en cours dans le circuit (ni en ligne, ni déclinées).
  scope :pending_proposals, -> { drafts.not_declined.where.not(proposed_by_id: nil) }
  # Le plus récemment mis en ligne d'abord ; les brouillons, eux, par création.
  scope :recent_first, -> { order(Arel.sql("published_at DESC NULLS FIRST"), created_at: :desc, id: :desc) }

  # Les carnets que voit un membre : ceux, en ligne, des hubs où il a adhéré.
  def self.visible_to(member)
    return none unless member
    published.where(hub_id: member.member_enrollments.select(:hub_id))
  end

  # Les auteurs proposables : les membres du hub (adhérents ou effectifs).
  def self.author_candidates(hub)
    Member.where(id: hub.member_enrollments.select(:member_id)).order(Arel.sql("lower(coalesce(name, email))"))
  end

  def published? = published_at.present?
  def proposal? = proposed_by_id.present?
  def declined? = declined_at.present?
  def pending_proposal? = proposal? && !published? && !declined?

  # Les propositions d'un membre, la plus récente d'abord.
  def self.proposed_by_member(member)
    where(proposed_by: member).order(created_at: :desc, id: :desc)
  end

  # Une couverture est possible si le PDF a un aperçu (poppler présent) et si
  # son fichier est bien sur le disque (base de dev importée sans fichiers).
  def cover_available?
    pdf.attached? && pdf.representable? && pdf.blob.service.exist?(pdf.blob.key)
  rescue StandardError
    false
  end

  def publish!
    return if published?
    update!(published_at: Time.current, declined_at: nil, **(proposal? ? { stage: "published", stage_changed_at: Time.current } : {}))
  end

  def unpublish!
    update!(published_at: nil)
  end

  # LA porte d'écriture, partagée par l'écran et l'API : les champs, le PDF
  # (fichier envoyé ou `signed_id` d'un envoi direct) et la liste ORDONNÉE des
  # auteurs (`nil` = on n'y touche pas). Tout ou rien.
  def apply(attributes = {}, pdf: nil, author_ids: nil, publish: nil)
    assign_attributes(attributes.to_h.stringify_keys.slice(*EDITABLE_ATTRIBUTES.map(&:to_s)))
    self.pdf = pdf if pdf.present?
    self.published_at = (publish ? (published_at || Time.current) : nil) unless publish.nil?
    if published_at.present?
      self.declined_at = nil
      self.stage = "published" if proposal?
    end
    transaction do
      save!
      sync_authors!(author_ids) unless author_ids.nil?
    end
    true
  rescue ActiveRecord::RecordInvalid
    false
  end

  def author_names = authors.map(&:display_name)

  # Une ouverture de la liseuse par un membre.
  def record_read!(member)
    reads.create!(member: member)
  end

  # Les chiffres de lecture de plusieurs carnets, en deux requêtes :
  # { carnet_id => { opens:, readers:, last_read_at: } }.
  def self.read_stats(notebooks)
    ids = notebooks.map(&:id)
    rows = NotebookRead.where(carnet_id: ids).group(:carnet_id)
                     .pluck(:carnet_id, Arel.sql("COUNT(*)"), Arel.sql("COUNT(DISTINCT member_id)"), Arel.sql("MAX(created_at)"))
    rows.to_h { |id, opens, readers, last| [ id, { opens: opens, readers: readers, last_read_at: last } ] }
  end

  # Qui a lu ce carnet : chaque lecteur, son nombre d'ouvertures et la dernière.
  def readers_summary
    reads.joins(:member).group("members.id")
         .order(Arel.sql("MAX(carnet_reads.created_at) DESC"))
         .pluck(Arel.sql("members.id"), Arel.sql("COALESCE(members.name, members.email)"), Arel.sql("COUNT(*)"), Arel.sql("MAX(carnet_reads.created_at)"))
         .map { |id, name, opens, last| { member_id: id, name: name, opens: opens, last_read_at: last } }
  end

  # Le proposant apprend que son carnet est en ligne, quelle que soit la porte
  # (atelier, Réglages, API) : après validation de la transaction.
  after_update_commit :notify_proposer_published, if: :proposal?

  private

  def notify_proposer_published
    return unless saved_change_to_published_at? && published_at_before_last_save.nil? && published?
    NotebooksMailer.proposal_published(self).deliver_later
  end

  def sync_authors!(ids)
    wanted = Array(ids).compact_blank.map(&:to_i).uniq
    allowed = self.class.author_candidates(hub).where(id: wanted).pluck(:id)
    wanted &= allowed
    notebook_authors.where.not(member_id: wanted).delete_all
    wanted.each_with_index do |member_id, index|
      author = notebook_authors.find_or_initialize_by(member_id: member_id)
      author.update!(position: index)
    end
    notebook_authors.reset
    authors.reset
  end

  # Le PDF mis en forme : obligatoire pour un carnet déposé par les admins et
  # pour tout carnet en ligne ; une proposition en route n'en a pas encore.
  def pdf_present_and_valid
    unless pdf.attached?
      errors.add(:pdf, :blank) unless proposal? && !published?
      return
    end
    errors.add(:pdf, :not_a_pdf) unless pdf.blob.content_type == "application/pdf"
    errors.add(:pdf, :too_big, size: "100 Mo") if pdf.blob.byte_size > MAX_PDF_SIZE
  end
end
