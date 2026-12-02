# v2 : la page d'une date Semisto Experience
# (`GET /api/v1/my/academy/experience/:id`), comme l'écran v1
# `Academio::ExperienceSlotsController#edit` : les propositions reçues (retenir,
# décliner, régler le minimum, annuler la session retenue), le formulaire de la
# date et sa suppression tant qu'elle n'a reçu aucune proposition.
class AcademyExperienceDateResource
  include Alba::Resource

  CHEMINS = Rails.application.routes.url_helpers

  Page = Struct.new(:slot, :propositions, :calendrier)

  root_key :academy_experience_date

  attribute :date do |p|
    s = p.slot
    etat = s.state
    {
      id: s.id, date: s.date.iso8601, debut: s.start_time, fin: s.end_time,
      etat: etat.to_s, etat_libelle: I18n.t("academio.experience.states.#{etat}"),
      type_id: s.training_type_id, lieu_id: s.training_location_id, theme: s.theme.to_s, notes: s.notes.to_s,
      date_limite: s.proposals_deadline&.iso8601, statut: s.status,
      # Fermer ou rouvrir : seulement une date que la coordination tient à la main.
      fermable: s.status.in?(ExperienceSlot::MANUAL_STATUSES)
    }
  end

  attribute(:types) { |p| p.calendrier.types.map { |t| { id: t.id, nom: t.name } } }
  attribute(:lieux) { |p| AcademyExperienceResource.lieux(p.calendrier) }

  attribute :session do |p|
    s = p.slot
    s.assigned? && s.project ? { nom: s.project.name, url: AcademyActivitiesResource.lien_session(s.project) } : nil
  end

  # La session retenue : annulée, ou annulable avec son remplissage.
  attribute :session_retenue do |p|
    choisie = p.slot.assigned? && p.slot.project ? p.propositions.find(&:selected?) : nil
    next nil unless choisie

    {
      proposition_id: choisie.id, titre: choisie.title,
      annulee_le: choisie.cancelled_at&.to_date&.iso8601,
      annulable: choisie.cancellable?,
      inscrits: choisie.cancellable? ? choisie.registered_count : nil,
      minimum: choisie.min_participants,
      sous_minimum: choisie.cancellable? && choisie.below_min?
    }
  end

  attribute(:propositions) { |p| p.propositions.map { |x| self.class.proposition(p.slot, x) } }
  attribute(:supprimable) { |p| p.propositions.empty? }

  attribute :liens do |p|
    { calendrier: "#{AcademyExperienceResource::RACINE}?year=#{p.slot.date.year}", v1: CHEMINS.edit_academio_experience_slot_path(p.slot) }
  end

  def self.proposition(slot, x)
    formateur = x.experience_trainer
    adhesion = formateur.membership_state
    {
      id: x.id, titre: x.title, formateur: formateur.name,
      adhesion: { cle: adhesion.to_s, libelle: I18n.t("academio.experience.trainers.#{adhesion == :none ? 'not_member' : adhesion}") },
      statut: x.status, statut_libelle: I18n.t("academio.experience.proposals.statuses.#{x.status}"),
      resume: x.summary.to_s,
      details: %i[program audience what_to_bring].filter_map do |champ|
        texte = x.public_send(champ)
        { libelle: ExperienceProposal.human_attribute_name(champ), texte: texte } if texte.present?
      end,
      minimum: x.min_participants, maximum: x.max_participants,
      prix_cents: x.price_cents, frais_cents: x.planned_costs_cents,
      frais: x.planned_costs.map do |c|
        { libelle: c["label"].presence || I18n.t("public.experience.form.cost_label"), montant_cents: c["amount_cents"].to_i }
      end,
      remuneration: I18n.t("academio.experience.proposals.billing_modes.#{x.billing_mode}"),
      facturation_nom: x.billing_name, facturation_numero: x.billing_number.presence,
      contact: x.show_email? ? formateur.email : I18n.t("academio.experience.proposals.email_hidden"),
      telephone: x.public_phone.presence,
      convention: I18n.t("academio.experience.proposals.agreement", version: x.experience_agreement.version,
                                                                      date: I18n.l(x.agreement_accepted_at, format: :short)),
      # Les gestes que l'écran v1 offre sur cette proposition.
      minimum_reglable: x.status.in?(%w[submitted declined selected]) && !x.cancelled?,
      retenable: (x.submitted? || x.declined?) && !slot.assigned?,
      declinable: x.submitted? && !slot.assigned?
    }
  end
end
