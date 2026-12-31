# 2026-10-23 — LE CIRCUIT ÉDITORIAL d'un carnet proposé par un membre (Michael) :
#
#   topic_proposed ──(relecteurs : sujet validé)──▶ topic_approved
#   topic_approved ──(auteur : envoie son manuscrit)──▶ manuscript_submitted
#   manuscript_submitted ──(relecteurs : à retravailler, avec un mot)──▶ changes_requested
#   changes_requested ──(auteur : nouvelle version)──▶ manuscript_submitted
#   manuscript_submitted ──(relecteurs : validé)──▶ in_design
#   in_design ──(graphiste : dépose le carnet mis en forme et publie)──▶ published
#   …à tout moment avant la publication ──(relecteurs : décliner)──▶ declined
#
# On propose un SUJET avant d'écrire : pas de document à la proposition. Le
# manuscrit de l'auteur (`manuscript`) est remplacé à chaque nouvelle version
# (`manuscript_version` les compte) ; il n'est jamais montré aux membres. Ce
# qu'ils lisent, c'est le `pdf` que le graphiste met en forme.
#
# Chaque étape prévient qui doit agir ensuite, par email : les relecteurs, le
# graphiste ou l'auteur. Sans équipe désignée, ce sont les admins du hub.
module Notebook::Editorial
  extend ActiveSupport::Concern

  STAGES = %w[topic_proposed topic_approved manuscript_submitted changes_requested in_design published declined].freeze
  # Les étapes où le geste revient à l'auteur, aux relecteurs, au graphiste.
  AUTHOR_STAGES = %w[topic_approved changes_requested].freeze
  REVIEW_STAGES = %w[topic_proposed manuscript_submitted].freeze
  DESIGN_STAGES = %w[in_design].freeze
  # Ce que l'auteur peut envoyer comme manuscrit : un traitement de texte ou un PDF.
  MANUSCRIPT_TYPES = %w[
    application/pdf
    application/msword
    application/vnd.openxmlformats-officedocument.wordprocessingml.document
    application/vnd.oasis.opendocument.text
    application/rtf text/rtf text/plain text/markdown
  ].freeze
  MANUSCRIPT_ACCEPT = ".pdf,.doc,.docx,.odt,.rtf,.txt,.md"

  class StepRefused < StandardError; end

  included do
    has_one_attached :manuscript

    validates :stage, inclusion: { in: STAGES }, allow_nil: true
    validate :manuscript_valid

    scope :in_stage, ->(*stages) { where(stage: stages.flatten) }
  end

  class_methods do
    # Un membre propose un SUJET de carnet : titre et descriptif, sans document,
    # dans un hub où il adhère. Il en est le premier auteur ; les relecteurs
    # sont prévenus.
    def propose(member:, hub:, attributes:)
      notebook = new(hub: hub, proposed_by: member, stage: "topic_proposed", stage_changed_at: Time.current)
      unless member.member_enrollments.exists?(hub_id: hub&.id)
        notebook.errors.add(:base, :hub_not_enrolled)
        return notebook
      end
      if notebook.apply(attributes, author_ids: [ member.id ], publish: false)
        notebook.send(:notify_team, :reviewer, :topic_proposed)
      end
      notebook
    end
  end

  def proposal_state = (stage || (published? ? "published" : "topic_proposed")).to_sym

  def awaiting_author? = AUTHOR_STAGES.include?(stage)
  def awaiting_review? = REVIEW_STAGES.include?(stage)
  def awaiting_design? = DESIGN_STAGES.include?(stage)
  # L'auteur peut (r)envoyer son manuscrit : sujet validé, à retravailler, ou
  # manuscrit déjà envoyé mais pas encore validé (une version corrigée le remplace).
  def accepts_manuscript? = %w[topic_approved changes_requested manuscript_submitted].include?(stage)

  # ── Les gestes ────────────────────────────────────────────────────────────

  def approve_topic!(note = nil)
    step!(from: %w[topic_proposed], to: "topic_approved", note: note)
    notify_author(:topic_approved)
  end

  def submit_manuscript!(file)
    raise StepRefused, :stage unless accepts_manuscript?
    self.manuscript = file
    self.manuscript_version += 1
    step!(from: %w[topic_approved changes_requested manuscript_submitted], to: "manuscript_submitted", note: :keep)
    notify_team(:reviewer, :manuscript_submitted)
  end

  def request_changes!(note)
    step!(from: %w[manuscript_submitted], to: "changes_requested", note: note)
    notify_author(:changes_requested)
  end

  def approve_manuscript!(note = nil)
    step!(from: %w[manuscript_submitted], to: "in_design", note: note)
    notify_author(:manuscript_approved)
    notify_team(:designer, :in_design)
  end

  # Le graphiste dépose le carnet mis en forme et le met en ligne d'un geste.
  # L'email « ton carnet est en ligne » part du rappel commun à toutes les portes.
  def publish_design!(pdf)
    raise StepRefused, :stage unless stage == "in_design"
    self.pdf = pdf if pdf.present?
    self.published_at = Time.current
    self.declined_at = nil
    step!(from: %w[in_design], to: "published", note: :keep)
  end

  def decline!(note = nil)
    raise StepRefused, :stage if published?
    self.declined_at = Time.current
    self.decline_note = note.to_s.strip.presence
    step!(from: STAGES - %w[published declined], to: "declined", note: :keep, any: !proposal?)
    notify_author(:declined)
  end

  # L'auteur peut retirer sa proposition tant qu'elle n'est pas partie en mise en forme.
  def withdrawable? = proposal? && %w[topic_proposed topic_approved manuscript_submitted changes_requested].include?(stage)

  # Qui doit agir maintenant : :author, :reviewer, :designer, ou nil.
  def next_actor
    return :author if awaiting_author?
    return :reviewer if awaiting_review?
    :designer if awaiting_design?
  end

  private

  def step!(from:, to:, note:, any: false)
    raise StepRefused, :stage unless any || from.include?(stage)
    self.stage = to
    self.stage_changed_at = Time.current
    self.review_note = note.to_s.strip.presence unless note == :keep
    save!
  end

  def notify_author(event)
    NotebooksMailer.editorial_author(self, event.to_s).deliver_later if proposed_by&.email.present?
  end

  # L'équipe éditoriale du hub pour ce rôle ; sans équipe, les admins du hub.
  def notify_team(role, event)
    NotebookTeamMember.recipients(hub, role).each do |email, name|
      NotebooksMailer.editorial_team(self, event.to_s, email, name).deliver_later
    end
  end

  def manuscript_valid
    return unless manuscript.attached?
    errors.add(:manuscript, :wrong_type) unless MANUSCRIPT_TYPES.include?(manuscript.blob.content_type)
    errors.add(:manuscript, :too_big, size: "100 Mo") if manuscript.blob.byte_size > Notebook::MAX_PDF_SIZE
  end
end
