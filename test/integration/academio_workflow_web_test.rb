require "test_helper"

# 2026-10-28 (Michael) — le workflow d'un type d'activité : remplir avec le
# déroulé conseillé ou copier celui d'une autre activité, régler une étape
# (moment, tâches, emails, événements), la monter, la supprimer. Grant academio,
# hub-scopé. La page du workflow est en React (`/app/academy/types/:id/workflow`) : la v1 y redirige,
# ses lectures se font par `GET /api/v1/my/academy/types/:id/workflow`, et les écritures (POST, PATCH,
# DELETE de la v1) restent testées ici.
class AcademioWorkflowWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
    @type = @hub.training_types.create!(name: "Concepteur·rice de forêts comestibles")
  end

  # Ce que l'écran React lit : le workflow du type (phases, étapes, emails déjà en place, rôles).
  def workflow_api
    get "/api/v1/my/academy/types/#{@type.id}/workflow"
    assert_response :success
    JSON.parse(response.body).fetch("academy_workflow")
  end

  def etapes_api = workflow_api["phases"].flat_map { |p| p["etapes"] }

  test "la page v1 du workflow mène à l'écran React, que l'étape soit ouverte ou non" do
    get academio_type_workflow_path(@type, step: 12)
    assert_redirected_to "/app/academy/types/#{@type.id}/workflow"
  end

  test "qui fait quoi par défaut se règle sur le type ; un non-membre du hub est ignoré" do
    patch roles_academio_type_workflow_path(@type), params: { roles: { coordination: users(:two).id, trainers: 999_999 } }
    assert_redirected_to academio_type_workflow_path(@type)
    assert_equal({ "coordination" => users(:two).id }, @type.reload.workflow_roles)
    coordination = workflow_api["roles"].find { |r| r["cle"] == "coordination" }
    assert_equal users(:two).id, coordination["choisi"]
    assert_includes workflow_api["personnes"].map { |p| p["nom"] }, users(:two).full_name
  end

  test "un workflow vide propose le déroulé conseillé, qui pose les six phases" do
    assert_empty etapes_api, "un workflow vide : l'écran propose le déroulé conseillé"

    post seed_academio_type_workflow_path(@type)
    assert_redirected_to academio_type_workflow_path(@type)
    assert_equal WorkflowTemplate::DEFAULT.size, @type.workflow_steps.count
    assert_equal WorkflowStep::PHASES, @type.workflow_steps.map(&:phase).uniq

    etapes = etapes_api
    assert_equal WorkflowTemplate::DEFAULT.size, etapes.size
    assert_operator etapes.flat_map { |e| e["actions"] }.count { |a| a["genre"] == "email" }, :>=, 3
    assert_includes etapes.map { |e| e["titre"] }, "Infos pratiques aux participant·es"
    assert_includes etapes.map { |e| e["moment"] }, "J-7 · chaque module · 9h"
  end

  test "le déroulé conseillé n'écrase jamais un workflow existant" do
    WorkflowTemplate.apply_default!(@type)
    @type.workflow_steps.first.update!(title: "Mon étape")
    assert_no_difference -> { WorkflowStep.count } do
      post seed_academio_type_workflow_path(@type)
    end
    assert_equal "Mon étape", @type.workflow_steps.first.title
  end

  test "copier le workflow d'une autre activité, emails compris" do
    source = @hub.training_types.create!(name: "Taille productive")
    WorkflowTemplate.apply_default!(source)

    assert_equal [ "Taille productive" ], workflow_api["copier_depuis"].map { |t| t["nom"] }

    post copy_academio_type_workflow_path(@type), params: { from: source.id }
    assert_equal source.workflow_steps.count, @type.workflow_steps.count
    email = @type.workflow_steps.flat_map(&:actions).find(&:email?)
    assert_includes email.body.to_plain_text, "{prenom}"
  end

  test "on ne copie pas le workflow d'un autre hub" do
    other = hubs(:catalunya).training_types.create!(name: "Ailleurs")
    WorkflowTemplate.apply_default!(other)
    post copy_academio_type_workflow_path(@type), params: { from: other.id }
    assert_response :not_found
    assert_equal 0, @type.workflow_steps.count
  end

  test "créer une étape : moment avant chaque module, une tâche et un email" do
    get new_academio_type_workflow_step_path(@type, phase: "before")
    assert_redirected_to academio_type_workflow_path(@type, new: "before")

    post academio_type_workflow_steps_path(@type), params: { workflow_step: {
      title: "Infos pratiques", phase: "before", anchor: "each_block", offset_amount: "10", offset_direction: "before", at_time: "08:30",
      actions_attributes: {
        "0" => { kind: "task", title: "Vérifier le covoiturage", assignee_role: "coordination", due_offset_days: "2", auto_check: "" },
        "1" => { kind: "email", title: "Infos pratiques", recipients: [ "", "participants" ], subject: "On se voit le {date_debut}",
                 body: "<p>Bonjour {prenom}</p>", send_mode: "review", catch_up: "1" }
      }
    } }
    step = @type.workflow_steps.last
    assert_redirected_to academio_type_workflow_path(@type, step: step.id)
    assert_equal -10, step.offset_days
    assert_equal "08:30", step.at_time
    assert_equal %w[task email], step.actions.map(&:kind)
    email = step.actions.last
    assert_equal [ "participants" ], email.recipients
    assert_equal "review", email.send_mode
    assert_equal "J-10 · chaque module · 8h30", step.moment_label
  end

  test "« + Email » recharge le formulaire avec un email vide, sans rien enregistrer" do
    assert_no_difference -> { WorkflowStep.count } do
      post academio_type_workflow_steps_path(@type), params: { add: "email", workflow_step: {
        title: "Étape", phase: "after", anchor: "last_day", offset_amount: "1", offset_direction: "after", at_time: "09:00",
        actions_attributes: { "0" => { kind: "task", title: "Une tâche" } }
      } }
    end
    assert_response :unprocessable_entity
    assert_select "[data-testid=workflow-action-fields-task]"
    assert_select "[data-testid=workflow-action-fields-email]"
    assert_select "lexxy-editor[data-testid=workflow-email-body]"
  end

  test "un email sans destinataire ni objet est refusé" do
    assert_no_difference -> { WorkflowStep.count } do
      post academio_type_workflow_steps_path(@type), params: { workflow_step: {
        title: "Étape", phase: "after", anchor: "last_day", offset_amount: "1", offset_direction: "after", at_time: "09:00",
        actions_attributes: { "0" => { kind: "email", title: "Un email", recipients: [ "" ], subject: "" } }
      } }
    end
    assert_response :unprocessable_entity
    assert_select "[data-testid=workflow-step-errors]"
  end

  test "modifier une étape, signaler une variable inconnue, retirer une action" do
    WorkflowTemplate.apply_default!(@type)
    step = @type.workflow_steps.find_by!(title: "Infos pratiques aux participant·es")
    email = step.actions.first

    patch academio_type_workflow_step_path(@type, step), params: { workflow_step: {
      title: "Infos pratiques", offset_amount: "10", offset_direction: "before",
      actions_attributes: { "0" => { id: email.id, subject: "Rendez-vous à {lieux}" } }
    } }
    assert_response :redirect
    assert_equal -10, step.reload.offset_days
    assert_equal [ "lieux" ], email.reload.unknown_variables

    action = workflow_api["phases"].flat_map { |p| p["etapes"] }.find { |e| e["id"] == step.id }["actions"].find { |a| a["id"] == email.id }
    assert_equal [ "lieux" ], action["variables_inconnues"]

    patch academio_type_workflow_step_path(@type, step), params: { workflow_step: {
      actions_attributes: { "0" => { id: email.id, _destroy: "1" } }
    } }
    assert_equal 0, step.reload.actions.count
  end

  test "monter une étape dans sa phase, au clavier comme à la souris" do
    WorkflowTemplate.apply_default!(@type)
    before = @type.workflow_steps.where(phase: "before").order(:position).to_a
    patch move_academio_type_workflow_step_path(@type, before.second, direction: "up")
    assert_equal [ before.second, before.first, *before.drop(2) ].map(&:id),
                 @type.workflow_steps.where(phase: "before").order(:position).pluck(:id)
  end

  test "« + » entre deux cartes insère l'étape juste après, dans le panneau de la toile" do
    WorkflowTemplate.apply_default!(@type)
    before = @type.workflow_steps.where(phase: "before").order(:position).to_a
    post academio_type_workflow_steps_path(@type), params: { workflow_step: {
      title: "Glissée", phase: "before", anchor: "first_day", offset_amount: "3", offset_direction: "before", at_time: "09:00",
      insert_after_id: before.first.id, actions_attributes: { "0" => { kind: "task", title: "Une tâche" } }
    } }
    step = @type.workflow_steps.find_by!(title: "Glissée")
    assert_redirected_to academio_type_workflow_path(@type, step: step.id)
    assert_equal [ before.first.id, step.id, *before.drop(1).map(&:id) ],
                 @type.workflow_steps.where(phase: "before").order(:position).pluck(:id)
  end

  test "les emails déjà en place sont des cartes de leur phase, qu'on allume et éteint d'un clic" do
    @type.workflow_steps.create!(title: "Une étape", phase: "prepare", anchor: "created", offset_days: 0, at_time: "09:00", position: 0)
    en_place = ->(phase) { workflow_api["phases"].find { |p| p["cle"] == phase }["deja_en_place"] }
    assert_includes en_place.call("publish").map { |e| e["cle"] }, "confirmation"
    assert_includes en_place.call("after").map { |e| e["cle"] }, "feedback"
    assert_not workflow_api["phases"].flat_map { |p| p["deja_en_place"] }.any? { |e| e["remplace"] },
               "sans email aux participant·es avant, le rappel part"

    patch lifecycle_academio_type_workflow_path(@type, kind: "feedback", enabled: "0")
    assert_redirected_to academio_type_workflow_path(@type)
    assert_not @type.reload.email_enabled?("feedback")
    assert @type.email_enabled?("reminder"), "les autres réglages ne bougent pas"
    assert_equal false, en_place.call("after").find { |e| e["cle"] == "feedback" }["actif"]

    patch lifecycle_academio_type_workflow_path(@type, kind: "nimporte", enabled: "0")
    assert_response :unprocessable_entity
  end

  test "le rappel J-7 annonce qu'il se tait quand le workflow porte les infos pratiques" do
    WorkflowTemplate.apply_default!(@type)
    rappel = workflow_api["phases"].flat_map { |p| p["deja_en_place"] }.find { |e| e["cle"] == "reminder" }
    assert rappel["remplace"], "le rappel J-7 dit qu'il se tait"
  end

  test "supprimer une étape emporte ses actions" do
    WorkflowTemplate.apply_default!(@type)
    step = @type.workflow_steps.first
    get edit_academio_type_workflow_step_path(@type, step)
    assert_redirected_to academio_type_workflow_path(@type, step: step.id)
    assert_includes etapes_api.map { |e| e["id"] }, step.id

    assert_difference -> { WorkflowAction.count }, -step.actions.count do
      delete academio_type_workflow_step_path(@type, step)
    end
    assert_not WorkflowStep.exists?(step.id)
  end

  test "supprimer le type emporte son workflow" do
    WorkflowTemplate.apply_default!(@type)
    assert_difference -> { WorkflowStep.count }, -WorkflowTemplate::DEFAULT.size do
      @type.destroy!
    end
  end

  test "isolation hub : le workflow d'un autre hub est introuvable" do
    other = hubs(:catalunya).training_types.create!(name: "Autre")
    get academio_type_workflow_path(other)
    assert_response :not_found
  end
end
