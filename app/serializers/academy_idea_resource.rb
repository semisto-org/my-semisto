# The card of an idea (`GET /api/v1/my/academy/ideas/:id`): who carries it, the
# seven answers, what is missing, the lists to answer from, and what a session
# created now would take. The writes go through `/api/v1/academio/ideas/:id`.
#
# A rich text comes sanitized (`…_html`), with its files when the editor can read it
# back (`…_editable`, `…_source_html`).
class AcademyIdeaResource
  include Alba::Resource

  Page = Data.define(:idea, :sessions) do
    def hub = idea.hub
  end

  root_key :academy_idea

  attribute(:tabs) { |_| AcademyActivitiesResource.tabs }
  attribute(:return_to) { |_| Academio::ReactLinks.ideas }

  attribute :idea do |p|
    i = p.idea
    {
      id: i.id, title: i.title, stage: i.stage, theme: i.theme, tags: i.tags, duration_days: i.duration_days, max_participants: i.max_participants,
      type: i.training_type && { id: i.training_type.id, name: i.training_type.name },
      owner: AcademyIdeasResource.owner(i),
      answered: i.answered, missing: i.missing,
      venue: i.training_location && { id: i.training_location.id, name: i.training_location.name, town: i.training_location.town },
      period: i.period, program: i.program, facilitators_note: i.facilitators_note,
      facilitators: i.hub.contacts.where(id: i.facilitator_ids).index_by(&:id).values_at(*i.facilitator_ids).compact.map { |c| { id: c.id, name: c.display_name } },
      price: AcademyIdeaResource.price(i),
      **AcademyIdeaResource.rich(i, :audience), **AcademyIdeaResource.rich(i, :takeaways), **AcademyIdeaResource.rich(i, :notes)
    }
  end

  attribute(:sessions) { |p| p.sessions.map { |s| AcademyIdeasResource.session(s) } }

  # « Ça intéresse qui ? »: null as long as the idea was not tested.
  attribute(:interest) { |p| AcademyIdeaInterestResource.summary(p.idea) }

  # The calculator of a type, on the costs of the idea.
  attribute :calculation do |p|
    { estimation: p.idea.price.as_json, source: nil, distribute: false, shared_pot_rate: nil, kinds: PriceEstimate.kinds_catalogue }
  end

  attribute :choices do |p|
    hub = p.hub
    {
      themes: IdeaNote::THEMES.map { |t| { key: t, label: I18n.t("idea_card.themes.#{t}") } },
      types: hub.training_types.order(:name).map { |t| { id: t.id, name: t.name, color: t.color.presence } },
      people: hub.users.where(kind: "human").by_name.map { |u| { id: u.id, name: u.full_name } },
      facilitators: Contact.offerable_facilitators(hub, p.idea.facilitator_ids).map { |c| { id: c.id, name: c.display_name } },
      venues: AcademyIdeaResource.venues(p.idea)
    }
  end

  # What « Créer l'activité » takes: the template of the type, then the idea over it.
  attribute :session_preview do |p|
    creation = Academio::SessionFromIdea.new(p.idea, days: [])
    form = creation.form
    {
      facilitators: p.hub.contacts.where(id: form.facilitator_ids).map(&:display_name), facilitators_from_type: p.idea.facilitator_ids.empty?,
      places: form.max_participants, price_euros: form.price_euros, price_from_type: !p.idea.own_price?,
      vat_rate: form.vat_rate, workflow_steps: form.workflow_steps_count, public_text: creation.public_text.present?
    }
  end

  SUGGESTED_VENUES = 3

  # The venues of the directory: those that suit the type, then those where the
  # Academy goes most often. The first ones that have a reason are suggested.
  def self.venues(idea)
    past = idea.hub.projects.where(kind: "academy").not_academy_cancelled.where.not(status: "trashed").group(:training_location_id).count
    rows = idea.hub.training_locations.order(:name).map do |l|
      { id: l.id, name: l.name, town: l.town, suits: idea.training_type_id.present? && l.compatible_training_type_ids.include?(idea.training_type_id), sessions: past[l.id].to_i }
    end
    rows = rows.sort_by.with_index { |r, n| [ r[:suits] ? 0 : 1, -r[:sessions], n ] }
    rows.each_with_index.map { |r, n| r.merge(suggested: n < SUGGESTED_VENUES && (r[:suits] || r[:sessions].positive?)) }
  end

  def self.price(idea)
    return nil unless idea.own_price?

    e = idea.price
    { price_cents: e.selected_price_incl_vat_cents, practiced: e.practiced_price?, participants: e.participants, break_even: e.break_even_participants, net_cents: e.net_cents }
  end

  def self.rich(idea, field)
    text = idea.public_send(field)
    editable = RichEditor.readable_back_with_attachments?(text)
    source = text.present? ? RichBodyWithAttachments.source_html(text) : (field == :notes ? idea.notes_html : "")
    html = field == :notes ? idea.notes_html : text
    { field => RichHtml.sanitized_html(html), "#{field}_editable": editable, "#{field}_source_html": (source if editable) }
  end
end
