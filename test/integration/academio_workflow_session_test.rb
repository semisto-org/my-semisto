require "test_helper"

# 2026-10-28 (Michael) — le workflow EXÉCUTÉ dans une session Academy : les
# échéances datées d'après les séances (chaque module, chaque journée), les
# tâches assignées au rôle, l'événement au calendrier du QG, les emails
# personnalisés (relire, variable manquante, rattrapage des inscriptions
# tardives), l'annulation, le report d'une séance, et l'onglet « Workflow ».
class AcademioWorkflowSessionTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @user = users(:two)
    sign_in_as @user
    post switch_hub_path(@hub)
    @hub.ensure_default_poles!
    @hq = Project.create!(hub: @hub, name: "Academy", kind: "circle", creator: @user, featured: true,
                          pole: @hub.poles.find_by!(canonical_key: "academy"), access: "invite_only")

    @type = @hub.training_types.create!(name: "Concepteur·rice de forêts comestibles")
    @location = @hub.training_locations.create!(name: "Ferme du Peuplier", address: "Rue du Bois 3, Yvoir")
    @activity = Project.create!(hub: @hub, name: "CFC 2027", kind: "academy", academy_status: "confirmed",
                                registration_mode: "closed", creator: @user, access: "invite_only", training_type: @type)
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    GmailAcademy.reset_token!
  end

  # ── Le calendrier ──────────────────────────────────────────────────────────

  test "chaque module a son échéance : deux suites de journées, deux infos pratiques" do
    step = step!("Infos pratiques", anchor: "each_block", offset: -7, at: "09:00")
    email!(step, "Infos pratiques", recipients: %w[participants])
    seance!(Date.new(2027, 3, 6))
    seance!(Date.new(2027, 3, 7))
    seance!(Date.new(2027, 5, 15))
    start!

    runs = @activity.workflow_runs.order(:due_at)
    assert_equal %w[each_block-0 each_block-1], runs.map(&:occurrence_key)
    assert_equal [ Time.zone.local(2027, 2, 27, 9), Time.zone.local(2027, 5, 8, 9) ], runs.map(&:due_at)
  end

  test "une séance déplacée recale l'échéance au lieu d'en créer une seconde" do
    email!(step!("Rappel", anchor: "first_day", offset: -2), "Rappel")
    seance = seance!(Date.new(2027, 3, 6))
    start!
    run = @activity.workflow_runs.sole

    seance.recordable.update!(starts_at: Time.zone.local(2027, 3, 13, 9), ends_at: Time.zone.local(2027, 3, 13, 17))
    Academio::WorkflowPlanner.sync!(@activity)
    assert_equal run.id, @activity.workflow_runs.sole.id
    assert_equal Time.zone.local(2027, 3, 11, 9), run.reload.due_at
  end

  test "sans séance, l'échéance attend ses dates ; une session annulée suspend" do
    email!(step!("Rappel", anchor: "each_day", offset: 0, at: "18:00"), "Fin de journée")
    start!
    run = @activity.workflow_runs.sole
    assert_nil run.due_at
    assert_equal "each_day-0", run.occurrence_key

    @activity.update!(academy_status: "cancelled")
    Academio::WorkflowPlanner.sync!(@activity)
    assert run.reload.suspended?
    @activity.update!(academy_status: "confirmed")
    Academio::WorkflowPlanner.sync!(@activity)
    assert run.reload.planned?
  end

  # ── Tâches et événements ───────────────────────────────────────────────────

  test "une tâche naît dans la liste Workflow, assignée au rôle ; la donnée la coche toute seule" do
    other = users(:one)
    @type.update!(workflow_roles: { "coordination" => other.id })
    step = step!("Définir l'essentiel", phase: "prepare", anchor: "created", offset: 0)
    step.actions.create!(kind: "task", title: "Choisir le lieu", assignee_role: "trainers", auto_check: "location", due_offset_days: 7)
    step.actions.create!(kind: "task", title: "Fixer les prix", assignee_role: "coordination", auto_check: "prices")
    @activity.update!(training_location: @location) # le lieu est déjà là

    start!
    lieu, prix = @activity.workflow_runs.order(:id).to_a
    assert lieu.done?
    assert_nil lieu.todo_recording, "une tâche déjà faite n'est pas créée"
    todo = prix.todo
    assert_equal "Fixer les prix", prix.todo_recording.title
    assert_equal [ other ], todo.assignees.to_a, "les tâches vont à qui tient le rôle"
    assert_equal I18n.t("academio.workflow.run.todo_list"), prix.todo_recording.parent.title
    assert @activity.members.include?(other), "la personne qui tient le rôle entre dans la session"

    category = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                                  recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 120_00), title: "Plein tarif")
    assert category
    Academio::WorkflowRunner.new(@activity).run!
    assert todo.reload.completed?, "la tâche se coche quand le prix existe"
  end

  # 2026-11-04 (Michael) : « Réserver l'hébergement » disait « Fait » dès le
  # lancement, alors que la tâche créée n'était pas cochée.
  test "une tâche créée mais pas cochée se lit « À faire » ; cochée, « Fait » ; jetée, « Tâche supprimée »" do
    step = step!("Logistique", phase: "prepare", anchor: "created", offset: 0)
    step.actions.create!(kind: "task", title: "Réserver l'hébergement", assignee_role: "coordination")

    start!
    run = @activity.workflow_runs.sole
    assert run.done?, "pour le moteur, la tâche est posée"
    assert_equal "task_open", run.display_status

    get participant_list_workflow_path(@list)
    assert_select "[data-testid=workflow-run][data-status=task_open] [data-testid=workflow-run-status]", text: "À faire"
    assert_select "[data-testid=workflow-run-status]", text: "Fait", count: 0

    run.todo.complete!(by: @user)
    assert_equal "done", run.reload.display_status
    get participant_list_workflow_path(@list)
    assert_select "[data-testid=workflow-run][data-status=done] [data-testid=workflow-run-status]", text: "Fait"

    run.todo.reopen!
    run.todo_recording.update!(status: "trashed")
    assert_equal "task_removed", run.reload.display_status
  end

  test "un événement se pose dans le calendrier du QG Academy, jamais dans la session" do
    step = step!("Logistique", anchor: "each_block", offset: -2, at: "14:00")
    step.actions.create!(kind: "event", title: "Charger le matériel", duration_minutes: 90)
    seance!(Date.new(2027, 3, 6))
    start!

    run = @activity.workflow_runs.sole
    assert run.done?
    entry = run.schedule_recording
    assert_equal @hq.id, entry.bucket_id
    assert_equal "Charger le matériel · CFC 2027", entry.title
    assert_equal Time.zone.local(2027, 3, 4, 14), entry.recordable.starts_at
    assert_equal 90.minutes, entry.recordable.ends_at - entry.recordable.starts_at
  end

  # ── Emails ────────────────────────────────────────────────────────────────

  test "un email part à l'heure dite, un par personne, variables remplacées ; les inscrit·es tardif·ves le rattrapent" do
    @activity.update!(training_location: @location)
    step = step!("Infos pratiques", anchor: "first_day", offset: -7)
    email!(step, "Infos pratiques · {session}", body: "<p>Bonjour {prenom}, rendez-vous le {date_debut} à {heure_debut}, {lieu}.</p>",
                 recipients: %w[participants coordination], catch_up: true)
    seance!(Date.current + 10)
    ada = inscrire!("Ada", "ada@example.com")
    start!
    run = @activity.workflow_runs.sole
    assert run.planned?

    travel_to(run.due_at + 1.minute) do
      assert_emails 2 do
        Academio::WorkflowRunner.new(@activity).run!
      end
    end
    assert run.reload.done?
    mail = ActionMailer::Base.deliveries.find { |m| m.to == [ "ada@example.com" ] }
    assert_equal "Infos pratiques · CFC 2027", mail.subject
    assert_includes mail.html_part.body.to_s, "Bonjour Ada, rendez-vous le"
    assert_includes mail.html_part.body.to_s, "Ferme du Peuplier"
    assert_includes ActionMailer::Base.deliveries.flat_map(&:to), TrainingMessageMailer::ACADEMY_INBOX

    journal = run.journal_message
    assert journal.sent?
    assert_equal [ ada.recordable.id ], journal.recipients.pluck(:participant_id)
    assert_empty Academio::TrainingMessages.missed_by(@activity), "le rattrapage manuel ignore les emails du workflow"

    inscrire!("Bruno", "bruno@example.com")
    assert_emails 1 do
      Academio::WorkflowRunner.new(@activity).run!
    end
    assert_equal [ "bruno@example.com" ], ActionMailer::Base.deliveries.last.to
    assert_includes ActionMailer::Base.deliveries.last.html_part.body.to_s, "Bonjour Bruno"
  end

  test "une variable sans valeur retient l'email et crée une tâche qui dit quoi compléter" do
    step = step!("Infos pratiques", anchor: "first_day", offset: -7)
    email!(step, "Infos", body: "<p>On se retrouve à {lieu}.</p>")
    seance!(Date.current + 10)
    inscrire!("Ada", "ada@example.com")
    start!
    run = @activity.workflow_runs.sole

    travel_to(run.due_at + 1.minute) do
      run_now!
      assert run.reload.blocked?
      assert_equal "le lieu", run.error
      assert_match "le lieu", run.todo_recording.title
      assert_no_emails { run_now! }

      @activity.update!(training_location: @location)
      assert_emails(1) { run_now! }
    end
    assert run.reload.done?
    assert run.todo.completed?, "la tâche « compléter » se coche à l'envoi"
  end

  test "un email à relire attend « Envoyer », avec une tâche ; l'onglet le montre et l'envoie" do
    step = step!("Équipe", anchor: "first_day", offset: -7)
    email!(step, "Détails pour l'équipe", recipients: %w[coordination], send_mode: "review")
    seance!(Date.current + 10)
    start!
    run = @activity.workflow_runs.sole
    travel_to(run.due_at + 1.minute) do
      assert_no_emails { run_now! }
      assert run.reload.review?
      assert_match "Relire et envoyer", run.todo_recording.title

      get participant_list_workflow_path(@list)
      assert_response :success
      assert_select "[data-testid=workflow-run-preview]"
      assert_emails(1) { post deliver_participant_list_workflow_run_path(@list, run) }
    end
    assert run.reload.done?
    assert run.todo.completed?
  end

  test "un email dont la date était passée au lancement ne part jamais" do
    email!(step!("Infos", anchor: "first_day", offset: -7), "Infos")
    seance!(Date.current + 2)
    inscrire!("Ada", "ada@example.com")
    assert_no_emails { start! }
    assert @activity.workflow_runs.sole.missed?
  end

  # ── L'onglet ──────────────────────────────────────────────────────────────

  test "l'onglet : rien ne part avant « Lancer » ; publier demande les prérequis ; décaler, passer, rétablir" do
    WorkflowTemplate.apply_default!(@type)
    get participant_list_workflow_path(@list)
    assert_response :success
    assert_select "[data-testid=tab-workflow][aria-current=page]"
    assert_select "[data-testid=session-workflow-start-button]"
    assert_equal 0, @activity.workflow_runs.count, "afficher l'onglet ne lance rien"

    post start_participant_list_workflow_path(@list)
    assert @activity.reload.workflow_started_at
    follow_redirect!
    assert_select "[data-testid=workflow-run]", minimum: 9
    assert_select "[data-testid=session-workflow-publish-button][disabled]"

    post publish_participant_list_workflow_path(@list)
    assert_nil @activity.reload.workflow_published_at, "sans lieu, dates ni prix, on ne publie pas"

    run = @activity.workflow_runs.joins(:step).find_by(workflow_steps: { anchor: "last_day" }, kind: "task")
    seance!(Date.current + 30)
    Academio::WorkflowPlanner.sync!(@activity)
    before = run.reload.due_at
    patch shift_participant_list_workflow_run_path(@list, run, days: 1)
    assert_equal before + 1.day, run.reload.due_at
    assert_equal 1, run.shift_days

    post skip_participant_list_workflow_run_path(@list, run)
    assert run.reload.skipped?
    Academio::WorkflowPlanner.sync!(@activity)
    assert run.reload.skipped?, "une échéance passée à la main le reste"
    post restore_participant_list_workflow_run_path(@list, run)
    assert run.reload.planned?
  end

  test "publier : une fois animateur·rices, lieu, dates et prix là, la session s'ouvre et l'étape « à la publication » prend sa date" do
    step = step!("Publier sur le site", phase: "publish", anchor: "published", offset: 0)
    step.actions.create!(kind: "task", title: "Mettre la page en ligne", assignee_role: "communication")
    start!
    assert_nil @activity.workflow_runs.sole.due_at

    animatrice = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Formatrice", email: "lea@example.com")
    @activity.update!(facilitator_ids: [ animatrice.id ], training_location: @location)
    seance!(Date.current + 30)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                       recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 120_00), title: "Plein tarif")
    post publish_participant_list_workflow_path(@list)
    assert @activity.reload.workflow_published_at
    assert_equal "open", @activity.registration_mode
    run = @activity.workflow_runs.sole
    assert run.done?
    assert_equal "Mettre la page en ligne", run.todo_recording.title
  end

  test "qui fait quoi se règle par session, parmi les membres du hub" do
    patch roles_participant_list_workflow_path(@list), params: { roles: { coordination: users(:one).id, communication: 0 } }
    assert_equal({ "coordination" => users(:one).id }, @activity.reload.workflow_roles)
    assert_equal users(:one), Academio::WorkflowRoles.holder(@activity, "trainers")
  end

  test "une session d'un autre hub reste invisible" do
    foreign = hubs(:catalunya)
    projet = Project.create!(hub: foreign, name: "Autre", kind: "academy", creator: users(:one), access: "invite_only")
    liste = Current.set(user: nil, session: nil) { projet.install_tool!(kind: "participant_list", name: "Participants", creator: users(:one)).root_recording }
    get participant_list_workflow_path(liste)
    assert_includes [ 403, 404 ], response.status
  end

  test "l'onglet Emails dit que le rappel J-7 est remplacé par le workflow lancé" do
    email!(step!("Infos pratiques", anchor: "first_day", offset: -7), "Infos pratiques")
    get participant_list_emails_path(@list)
    assert_select "[data-testid=email-setting][data-setting-kind=reminder][data-setting-enabled=true]"

    @activity.update_columns(workflow_started_at: Time.current)
    get participant_list_emails_path(@list)
    assert_select "[data-testid=email-setting][data-setting-kind=reminder][data-setting-enabled=false]", text: /remplacé par les infos pratiques/
  end

  private

  def step!(title, anchor:, offset: 0, at: "09:00", phase: "before")
    @type.workflow_steps.create!(title: title, phase: phase, anchor: anchor, offset_days: offset, at_time: at, position: @type.workflow_steps.count)
  end

  def email!(step, subject, body: "<p>Bonjour {prenom}</p>", recipients: %w[participants], send_mode: "auto", catch_up: true)
    step.actions.create!(kind: "email", title: subject, subject: subject, body: body, recipients: recipients,
                         send_mode: send_mode, catch_up: catch_up)
  end

  def seance!(date)
    Recording.compose!(bucket: @activity, creator: @user, parent: @activity.schedule_root!(creator: @user),
                       recordable: ScheduleEntry.new(starts_at: Time.zone.local(date.year, date.month, date.day, 9),
                                                     ends_at: Time.zone.local(date.year, date.month, date.day, 17)),
                       title: "Journée")
  end

  def inscrire!(prenom, email)
    contact = @hub.contacts.create!(kind: "person", first_name: prenom, last_name: "Martin", email: email)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                       recordable: Participant.new(contact: contact, status: "confirmed", source: "manual"), title: contact.display_name)
  end

  def start!
    @activity.update_columns(workflow_started_at: Time.current)
    run_now!
  end

  def run_now! = Academio::WorkflowRunner.new(@activity.reload).run!
end
