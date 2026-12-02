# v2 : le formulaire « Ajouter une activité » de l'Academy
# (`GET /api/v1/my/academy/nouvelle?type=`), d'après l'écran v1
# `/academio/activities/new` : les types du catalogue, puis, le type choisi, le
# formulaire pré-rempli de son gabarit (`Academio::NewSession.for_type`), les
# lieux (compatibles avec le type d'abord) et les animateur·rices proposables.
class AcademyNouvelleResource
  include Alba::Resource

  CHEMINS = Rails.application.routes.url_helpers

  root_key :academy_nouvelle

  attribute :types do |_|
    hub = params[:hub]
    hub.training_types.order(:name).includes(:workflow_steps).map do |t|
      { id: t.id, nom: t.name, couleur: t.color.presence, description: t.description.presence, etapes: t.workflow_steps.size }
    end
  end

  attribute :formulaire do |form|
    next nil unless form

    {
      type_id: form.training_type_id,
      nom: form.name,
      journees: form.days.map { |d| { date: d["date"].presence, debut: d["starts"], fin: d["ends"] } },
      lieu_id: form.training_location_id,
      animateur_ids: form.facilitator_ids,
      prix: form.price_euros,
      acompte: form.deposit_euros,
      tva: form.vat_rate,
      places: form.max_participants,
      inscription: form.registration_mode,
      hebergement: form.requires_accommodation ? true : false,
      lancer_workflow: form.start_workflow ? true : false,
      etapes_workflow: form.workflow_steps_count
    }
  end

  # Les lieux du hub, compatibles avec le type d'abord (comme la v1).
  attribute :lieux do |form|
    next [] unless form

    type_id = form.training_type_id
    params[:hub].training_locations.order(:name).to_a
                .map { |l| { id: l.id, nom: l.name, compatible: l.compatible_training_type_ids.include?(type_id) } }
                .partition { |l| l[:compatible] }.flatten
  end

  # L'annuaire Academy, plus les animateur·rices déjà choisis par le gabarit.
  attribute :animateurs do |form|
    next [] unless form

    Contact.animateurs_proposables(params[:hub], form.facilitator_ids).map { |c| { id: c.id, nom: c.display_name } }
  end

  attribute :modes_inscription do |_|
    Project::REGISTRATION_MODES.map { |m| { cle: m, libelle: I18n.t("academio.registration_mode.#{m}") } }
  end

  attribute(:liens) { |_| { nouveau_type: CHEMINS.new_academio_type_path } }
end
