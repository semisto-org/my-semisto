# v2 : Semisto Experience dans l'Espace Membre, ce que rend
# `MySemisto::ExperienceController#index` (`experience/index`) : mes activités
# retenues (à venir, passées), mes propositions en cours d'examen, et mon lien
# pour proposer une activité sur une autre date.
#
# Les règles sont celles de la v1 : formateur si un de mes contacts (member_id
# ou e-mail, tous hubs) est un `ExperienceTrainer` ; une activité est la mienne
# si ma proposition y est RETENUE (`session_for`, sinon nil, donc 404).
class ExperienceSpaceScreen
  attr_reader :member

  def initialize(user, impersonation: false, today: Date.current)
    @member = MemberActor.of(user)
    @impersonation = impersonation
    @today = today
  end

  def not_found? = member.nil?

  # Réservé aux membres de l'association (`require_asbl_member!`), sauf en prise d'identité.
  def allowed? = @impersonation || member.asbl_member?

  def trainers = @trainers ||= ExperienceTrainer.for_member(member).includes(:hub, :contact).to_a

  # Pas formateur Experience : 404 (`index` lève RecordNotFound en v1).
  def trainer? = trainers.any?

  # La proposition RETENUE de cette activité, portée par un de mes contacts.
  def session_for(activity_id)
    ExperienceProposal.where(status: "selected", project_id: activity_id.to_s[/\A\d+\z/].to_i, experience_trainer_id: trainers.map(&:id))
                      .includes(:project, experience_slot: :training_location).first&.then { |p| p.project ? p : nil }
  end

  def as_json(*)
    proposals = ExperienceProposal.where(experience_trainer_id: trainers.map(&:id)).includes(:project, experience_slot: :training_location).to_a
    selected = proposals.select { |p| p.selected? && p.project }
    upcoming = selected.select { |p| p.experience_slot.date >= @today }.sort_by { |p| p.experience_slot.date }
    past = selected.select { |p| p.experience_slot.date < @today }.sort_by { |p| p.experience_slot.date }.reverse
    pending = proposals.select(&:submitted?).sort_by { |p| p.experience_slot.date }
    counts = upcoming.to_h { |p| [ p.project_id, ExperienceBroadcast.recipient_emails(p.project).size ] }

    {
      subtitle: t("subtitle"),
      sections: [ [ :upcoming, upcoming ], [ :past, past ] ].reject { |_, list| list.empty? }.map do |key, list|
        { key: key.to_s, label: t("sections.#{key}"), sessions: list.map { |p| carte(p, key == :upcoming && !p.cancelled? ? counts[p.project_id].to_i : nil) } }
      end,
      pending_label: t("sections.pending"),
      pending: pending.map do |p|
        { id: p.id, title: p.title, date: I18n.l(p.experience_slot.date, format: "%-d %B %Y"), status: t("in_review") }
      end,
      empty: upcoming.empty? && past.empty? && pending.empty? ? t("empty") : nil,
      propose: trainers.map do |trainer|
        { label: trainers.size > 1 ? t("propose_in", hub: trainer.hub.name) : t("propose"), href: propose_url(trainer) }
      end
    }
  end

  # « Samedi 13 mars 2027, 09:30 – 15:30 » : la ligne de date de la v1.
  def self.date_line(slot)
    "#{I18n.l(slot.date, format: '%A %-d %B %Y').capitalize}, #{slot.start_time} – #{slot.end_time}"
  end

  private

  def t(key, **) = I18n.t("my_semisto.experience.#{key}", **)

  def carte(proposal, count)
    slot = proposal.experience_slot
    {
      id: proposal.project_id,
      name: proposal.project.name,
      cancelled: proposal.cancelled? ? t("cancelled") : nil,
      date: self.class.date_line(slot),
      place: slot.training_location&.name,
      registered: count && t("registered", count: count, min: proposal.min_participants, max: proposal.max_participants),
      href: "/app/member/experience/#{proposal.project_id}"
    }
  end

  # Le lien de proposition vit sur l'app principale (`public_experience_url`),
  # comme la v1 et les e-mails.
  def propose_url(trainer)
    Rails.application.routes.url_helpers.public_experience_url(trainer.token, **ActionMailer::Base.default_url_options)
  end
end
