require "test_helper"

# 2026-10-28 (Michael) — « Ajouter une activité » ouvre un formulaire PROPRE à
# une session Academy (Academio::NewSession) : le type d'abord, puis le nom, les
# journées (une séance chacune), le lieu, les animateur·rices, le prix, les
# places, et le lancement du workflow du type.
class AcademioNewSessionWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
    @formatrice = @hub.contacts.create!(kind: "person", first_name: "Iris", last_name: "Formatrice")
    @type = @hub.training_types.create!(name: "Stage court", description: "Cinq jours au jardin",
                                        default_categories: "Adulte | 350 | 100 | 14", trainer_ids: [ @formatrice.id ])
    @lieu = @hub.training_locations.create!(name: "Les 4 Sources")
  end

  test "sans type, la page propose les types du hub" do
    get new_academio_activity_path
    assert_response :success
    assert_select "h1", text: "Nouvelle activité"
    assert_select "[data-testid=new-session-type-#{@type.id}][href=?]", new_academio_activity_path(training_type_id: @type.id)
    assert_select "[data-testid=new-session-form]", 0
  end

  test "le formulaire est pré-rempli d'après le type" do
    get new_academio_activity_path(training_type_id: @type.id)
    assert_response :success
    assert_select "[data-testid=new-session-form][action=?]", academio_activities_path do
      assert_select "input[type=hidden][name='session[training_type_id]'][value=?]", @type.id.to_s
      assert_select "[data-testid=new-session-name][value=?]", "Stage court"
      assert_select "[data-testid=new-session-price][value=?]", "350"
      assert_select "[data-testid=new-session-deposit][value=?]", "100"
      assert_select "[data-testid=new-session-seats][value=?]", "14"
      assert_select "input[type=hidden][name='session[facilitator_ids][]'][value=?]", @formatrice.id.to_s
      assert_select "[data-session-days-target=rows] [data-testid=new-session-day-date]", 1
      assert_select "[data-testid=new-session-location] option[value=?]", @lieu.id.to_s
    end
  end

  # 2026-12-01 (Mohammad) — un type sans tarif par défaut NI modèle de coûts
  # (souvent aussi sans workflow) faisait une erreur 500 : le prix calculé
  # valait `false`, et `euros(false)` cassait. Le formulaire s'ouvre, prix vide,
  # et la session se crée même si l'on coche « lancer le workflow ».
  test "un type sans tarif, sans modèle de coûts ni workflow s'ouvre et se lance" do
    nu = @hub.training_types.create!(name: "Balade nue")
    assert nu.cost_model.blank?

    get new_academio_activity_path(training_type_id: nu.id)
    assert_response :success
    assert_select "[data-testid=new-session-price]" do |inputs|
      assert inputs.first["value"].blank?
    end

    assert_difference -> { @hub.projects.where(kind: "academy").count }, 1 do
      post academio_activities_path, params: { session: {
        training_type_id: nu.id, name: "Balade nue — avril", start_workflow: "1",
        days: [ { date: "2027-04-10", starts: "09:00", ends: "12:00" } ]
      } }
    end
    session = @hub.projects.order(:id).last
    assert_redirected_to participant_list_overview_path(session.training_root)
  end

  test "crée la session, ses séances, son prix, et y mène" do
    assert_difference -> { @hub.projects.where(kind: "academy").count }, 1 do
      post academio_activities_path, params: { session: {
        training_type_id: @type.id, name: "Stage court — mars", training_location_id: @lieu.id,
        facilitator_ids: [ "", @formatrice.id ], price_euros: "320", deposit_euros: "80", vat_rate: "0",
        max_participants: "12", registration_mode: "invite", requires_accommodation: "1", start_workflow: "0",
        days: [ { date: "2027-03-16", starts: "09:30", ends: "16:30" },
                { date: "2027-03-15", starts: "09:00", ends: "17:00" },
                { date: "", starts: "09:00", ends: "17:00" } ]
      } }
    end
    session = @hub.projects.order(:id).last
    assert_redirected_to participant_list_overview_path(session.training_root)

    assert_equal "academy", session.kind
    assert_equal @type, session.training_type
    assert_equal @lieu, session.training_location
    assert_equal [ @formatrice.id ], session.facilitator_ids
    assert_equal 12, session.max_participants
    assert_equal "invite", session.registration_mode
    assert session.requires_accommodation
    assert_equal Date.new(2027, 3, 15), session.starts_on
    assert_equal Date.new(2027, 3, 16), session.ends_on
    assert session.members.include?(@user)

    base = session.training_root.recordable.base_category
    assert_equal 32000, base.price_cents
    assert_equal 8000, base.deposit_cents

    seances = Recording.active.where(bucket: session, recordable_type: "ScheduleEntry").map(&:recordable).sort_by(&:starts_at)
    assert_equal 2, seances.size
    assert_equal Time.zone.local(2027, 3, 15, 9, 0), seances.first.starts_at
    assert_equal Time.zone.local(2027, 3, 16, 16, 30), seances.last.ends_at
    assert_equal "Les 4 Sources", seances.first.location
    assert_equal [ @formatrice.id ], seances.first.facilitator_ids.map(&:to_i)
    assert_nil session.workflow_started_at
  end

  test "lance le workflow du type quand la case est cochée" do
    WorkflowTemplate.apply_default!(@type)
    assert @type.workflow_steps.any?

    post academio_activities_path, params: { session: {
      training_type_id: @type.id, name: "Stage court — avril", start_workflow: "1", registration_mode: "open",
      days: [ { date: 2.months.from_now.to_date.iso8601, starts: "09:00", ends: "17:00" } ]
    } }
    session = @hub.projects.order(:id).last
    assert session.workflow_started_at
  end

  test "un nom vide ou une journée qui finit avant de commencer réaffiche le formulaire" do
    assert_no_difference -> { Project.count } do
      post academio_activities_path, params: { session: {
        training_type_id: @type.id, name: "", registration_mode: "open",
        days: [ { date: "2027-03-15", starts: "17:00", ends: "09:00" } ]
      } }
    end
    assert_response :unprocessable_content
    assert_select "[data-testid=new-session-errors]", text: /finit avant de commencer/
    assert_select "[data-session-days-target=rows] [data-testid=new-session-day-date][value=?]", "2027-03-15"
  end

  test "isolation : un type ou un lieu d'un autre hub n'est pas accepté" do
    ailleurs = hubs(:catalunya).training_types.create!(name: "Poda")
    lieu_ailleurs = hubs(:catalunya).training_locations.create!(name: "Lleida")

    get new_academio_activity_path(training_type_id: ailleurs.id)
    assert_select "[data-testid=new-session-form]", 0

    assert_no_difference -> { Project.count } do
      post academio_activities_path, params: { session: { training_type_id: ailleurs.id, name: "Poda", registration_mode: "open" } }
    end
    assert_response :unprocessable_content

    post academio_activities_path, params: { session: { training_type_id: @type.id, name: "Ici", registration_mode: "open",
                                                         training_location_id: lieu_ailleurs.id } }
    assert_nil @hub.projects.order(:id).last.training_location
  end

  test "sans le grant Academy, la porte est fermée" do
    InterfaceGrant.where(user: @user, interface: "academio").delete_all
    get new_academio_activity_path
    assert_response :redirect
  end
end
