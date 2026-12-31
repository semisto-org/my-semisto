# v2 : le formulaire « Ajouter une activité » de l'Academy
# (`GET /api/v1/my/academy/sessions/new?type=`), d'après l'écran v1
# `/academio/activities/new` : les types du catalogue, puis, le type choisi, le
# formulaire pré-rempli de son gabarit (`Academio::NewSession.for_type`), les
# lieux (compatibles avec le type d'abord) et les animateur·rices proposables.
class AcademyNewsItemResource
  include Alba::Resource


  root_key :academy_news_item

  attribute :types do |_|
    hub = params[:hub]
    hub.training_types.order(:name).includes(:workflow_steps).map do |t|
      { id: t.id, name: t.name, color: t.color.presence, description: t.description.presence, steps: t.workflow_steps.size }
    end
  end

  attribute :form do |form|
    next nil unless form

    {
      type_id: form.training_type_id,
      name: form.name,
      days: form.days.map { |d| { date: d["date"].presence, start: d["starts"], finish: d["ends"] } },
      venue_id: form.training_location_id,
      facilitator_ids: form.facilitator_ids,
      price: form.price_euros,
      deposit: form.deposit_euros,
      vat: form.vat_rate,
      places: form.max_participants,
      registration: form.registration_mode,
      accommodation: form.requires_accommodation ? true : false,
      launch_workflow: form.start_workflow ? true : false,
      workflow_steps: form.workflow_steps_count
    }
  end

  # Les lieux du hub, compatibles avec le type d'abord (comme la v1).
  attribute :locations do |form|
    next [] unless form

    type_id = form.training_type_id
    params[:hub].training_locations.order(:name).to_a
                .map { |l| { id: l.id, name: l.name, compatible: l.compatible_training_type_ids.include?(type_id) } }
                .partition { |l| l[:compatible] }.flatten
  end

  # L'annuaire Academy, plus les animateur·rices déjà choisis par le gabarit.
  attribute :facilitators do |form|
    next [] unless form

    Contact.offerable_facilitators(params[:hub], form.facilitator_ids).map { |c| { id: c.id, name: c.display_name } }
  end

  attribute :registration_modes do |_|
    Project::REGISTRATION_MODES.map { |m| { key: m, label: I18n.t("academio.registration_mode.#{m}") } }
  end

  attribute(:links) { |_| { new_type: Academio::ReactLinks.new_type } }
end
