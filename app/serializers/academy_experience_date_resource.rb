# v2 : la page d'une date Semisto Experience
# (`GET /api/v1/my/academy/experience/:id`), comme l'écran v1
# `Academio::ExperienceSlotsController#edit` : les propositions reçues (retenir,
# décliner, régler le minimum, annuler la session retenue), le formulaire de la
# date et sa suppression tant qu'elle n'a reçu aucune proposition.
class AcademyExperienceDateResource
  include Alba::Resource


  Page = Struct.new(:slot, :proposals, :calendar)

  root_key :academy_experience_date

  attribute :date do |p|
    s = p.slot
    state = s.state
    {
      id: s.id, date: s.date.iso8601, start: s.start_time, finish: s.end_time,
      state: state.to_s, state_label: I18n.t("academio.experience.states.#{state}"),
      type_id: s.training_type_id, venue_id: s.training_location_id, theme: s.theme.to_s, notes: s.notes.to_s,
      limit_date: s.proposals_deadline&.iso8601, status: s.status,
      # Fermer ou rouvrir : seulement une date que la coordination tient à la main.
      closable: s.status.in?(ExperienceSlot::MANUAL_STATUSES)
    }
  end

  attribute(:types) { |p| p.calendar.types.map { |t| { id: t.id, name: t.name } } }
  attribute(:locations) { |p| AcademyExperienceResource.locations(p.calendar) }

  attribute :session do |p|
    s = p.slot
    s.assigned? && s.project ? { name: s.project.name, url: AcademyActivitiesResource.session_link(s.project) } : nil
  end

  # La session retenue : annulée, ou annulable avec son remplissage.
  attribute :retained_session do |p|
    chosen = p.slot.assigned? && p.slot.project ? p.proposals.find(&:selected?) : nil
    next nil unless chosen

    {
      proposal_id: chosen.id, title: chosen.title,
      cancelled_on: chosen.cancelled_at&.to_date&.iso8601,
      cancellable: chosen.cancellable?,
      registrants: chosen.cancellable? ? chosen.registered_count : nil,
      minimum: chosen.min_participants,
      under_minimum: chosen.cancellable? && chosen.below_min?
    }
  end

  attribute(:proposals) { |p| p.proposals.map { |x| self.class.proposal(p.slot, x) } }
  attribute(:deletable) { |p| p.proposals.empty? }

  attribute :links do |p|
    { calendar: "#{AcademyExperienceResource::ROOT}?year=#{p.slot.date.year}" }
  end

  def self.proposal(slot, x)
    trainer = x.experience_trainer
    membership = trainer.membership_state
    {
      id: x.id, title: x.title, trainer: trainer.name,
      membership: { key: membership.to_s, label: I18n.t("academio.experience.trainers.#{membership == :none ? 'not_member' : membership}") },
      status: x.status, status_label: I18n.t("academio.experience.proposals.statuses.#{x.status}"),
      digest: x.summary.to_s,
      details: %i[program audience what_to_bring].filter_map do |field|
        text = x.public_send(field)
        { label: ExperienceProposal.human_attribute_name(field), text: text } if text.present?
      end,
      minimum: x.min_participants, maximum: x.max_participants,
      price_cents: x.price_cents, fees_cents: x.planned_costs_cents,
      costs: x.planned_costs.map do |c|
        { label: c["label"].presence || I18n.t("public.experience.form.cost_label"), amount_cents: c["amount_cents"].to_i }
      end,
      remuneration: I18n.t("academio.experience.proposals.billing_modes.#{x.billing_mode}"),
      billing_name: x.billing_name, billing_number: x.billing_number.presence,
      contact: x.show_email? ? trainer.email : I18n.t("academio.experience.proposals.email_hidden"),
      phone: x.public_phone.presence,
      agreement: I18n.t("academio.experience.proposals.agreement", version: x.experience_agreement.version,
                                                                      date: I18n.l(x.agreement_accepted_at, format: :short)),
      # Les gestes que l'écran v1 offre sur cette proposition.
      minimum_reglable: x.status.in?(%w[submitted declined selected]) && !x.cancelled?,
      retenable: (x.submitted? || x.declined?) && !slot.assigned?,
      declinable: x.submitted? && !slot.assigned?
    }
  end
end
