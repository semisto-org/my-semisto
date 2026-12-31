require "test_helper"

# « ✓ Emailing tasks every Monday » — leur bascule, dans la barre permanente de
# « My tasks », relevée le 2026-08-02.
#
# C'est le pendant hebdomadaire du résumé quotidien (#558) : là ce qui a bougé,
# ici ce qui reste à faire. Un lundi matin, la question n'est pas « qu'est-ce
# que j'ai raté ? » mais « qu'est-ce qui m'attend ? ».
class WeeklyTasksEmailTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @user.update!(weekly_tasks_email_enabled: false)
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @projet.project_memberships.create!(user: @user)
    @todoset = @projet.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @projet, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Chantier")
  end

  # #784 — la bascule est devenue un <button> (elle porte une pastille ✓ quand
  # elle est active, ce qu'un submit_tag ne sait pas faire). Sur la page pleine
  # elle reste dans la barre permanente ; dans la popup, elle est en haut à droite.
  test "la bascule est dans la barre permanente, et son libellé dit l'état" do
    get my_tasks_path(ancienne: 1)
    assert_select "[data-testid=perma-toolbar] [data-testid=weekly-tasks-toggle]",
                  text: /#{Regexp.escape(I18n.t("ui.weekly_tasks_off"))}/

    @user.update!(weekly_tasks_email_enabled: true)
    get my_tasks_path(ancienne: 1)
    assert_select "[data-testid=weekly-tasks-toggle]", text: /#{Regexp.escape(I18n.t("ui.weekly_tasks_on"))}/
  end

  # Depuis la popup, la bascule ne doit ni la fermer ni ramener la page de fond.
  test "depuis la popup, la bascule renvoie le contenu de la popup" do
    patch weekly_tasks_email_account_path, params: { enabled: "1", popup: "1" }
    assert_redirected_to my_tasks_popup_path
    assert @user.reload.weekly_tasks_email_enabled?
  end

  test "la bascule allume et éteint" do
    patch weekly_tasks_email_account_path, params: { enabled: "1" }
    assert @user.reload.weekly_tasks_email_enabled?

    patch weekly_tasks_email_account_path, params: { enabled: "0" }
    assert_not @user.reload.weekly_tasks_email_enabled?
  end

  # Le même piège qu'au résumé quotidien : `update_notifications` recalcule les
  # types sourdinés à partir du formulaire, et un interrupteur isolé n'en envoie
  # aucun. Un interrupteur ne doit toucher que ce qu'il montre.
  test "la bascule ne touche à rien d'autre" do
    @user.update!(muted_notification_kinds: [], daily_digest_enabled: true, quiet_hours_days: [ 1, 2 ])

    patch weekly_tasks_email_account_path, params: { enabled: "1" }
    @user.reload

    assert_empty @user.muted_notification_kinds
    assert @user.daily_digest_enabled?
    assert_equal [ 1, 2 ], @user.quiet_hours_days
  end

  test "seul un volontaire reçoit l'email" do
    tache("Tailler les pommiers")

    # L'autre a du travail ouvert, LUI AUSSI : sans ça, il ne recevrait rien de
    # toute façon et le test ne prouverait pas l'opt-in.
    other = users(:two)
    @projet.project_memberships.create!(user: other)
    tache("Sa tâche à lui").recordable.assignees << other
    other.update!(weekly_tasks_email_enabled: false)
    @user.update!(weekly_tasks_email_enabled: true)

    assert_emails 1 do
      perform_enqueued_jobs { WeeklyTasksEmailJob.perform_now }
    end
    assert_equal [ @user.email_address ], ActionMailer::Base.deliveries.last.to
  end

  # Un message hebdomadaire qui annonce zéro tâche apprend à ignorer les suivants.
  test "sans rien à faire, pas d'email" do
    @user.update!(weekly_tasks_email_enabled: true)

    assert_emails 0 do
      perform_enqueued_jobs { WeeklyTasksEmailJob.perform_now }
    end
  end

  # Boucle « emails utiles » (2026-09-27) — l'email dit LA SEMAINE. Ce qui est en
  # retard ou à rendre d'ici dimanche est listé ; le reste (sans échéance cette
  # semaine, pas prioritaire) n'est plus qu'un nombre. Et le sujet ne compte que
  # ce qui presse : « Tes 92 tâches de la semaine » était faux.
  test "l'email liste la semaine, groupée par hub ; le reste est un nombre" do
    tache("Tailler les pommiers", due_on: Date.current.end_of_week)
    tache("Commander les greffons", due_on: Date.current - 2)
    tache("Relire le guide des variétés")                          # sans échéance
    tache("Préparer l'AG", due_on: Date.current.end_of_week + 3)   # la semaine prochaine
    @user.update!(weekly_tasks_email_enabled: true)

    email = MyTasksMailer.weekly(@user)
    body = email.html_part.body.to_s

    assert_match @hub.name, body
    assert_match "Tailler les pommiers", body
    assert_match "Commander les greffons", body
    assert_no_match(/Relire le guide/, body, "sans échéance ni priorité : compté, pas listé")
    assert_no_match(/Préparer l&#39;AG/, body, "la semaine prochaine n'est pas cette semaine")
    assert_match "Et 2 autres tâches ouvertes, sans échéance cette semaine.", body
    assert_equal "2 tâches pour ta semaine, dont 1 en retard", email.subject
    assert_match "Tailler les pommiers", email.text_part.body.to_s
  end

  test "rien d'urgent cette semaine : l'email le dit, sans prétendre le contraire" do
    tache("Relire le guide des variétés")
    @user.update!(weekly_tasks_email_enabled: true)

    email = MyTasksMailer.weekly(@user)
    assert_equal "Ta semaine sur My Semisto : rien d'urgent", email.subject
    assert_match I18n.t("mailers.weekly_tasks.nothing_urgent").split(".").first, email.html_part.body.to_s
  end

  test "un retard d'une autre année dit son année" do
    former = Date.new(Date.current.year - 1, 11, 1)
    tache("Contracter l'assurance", due_on: former)
    @user.update!(weekly_tasks_email_enabled: true)

    body = MyTasksMailer.weekly(@user).html_part.body.to_s
    assert_match I18n.l(former, format: :long), body, "« 1 nov. » se lisait comme une date à venir"
  end

  test "dix lignes par pile, puis un lien vers « Mes tâches »" do
    12.times { |i| tache("Échéance #{i}", due_on: Date.current) }
    @user.update!(weekly_tasks_email_enabled: true)

    body = MyTasksMailer.weekly(@user).html_part.body.to_s
    assert_match "et 2 autres →", body
    assert_equal 10, body.scan(/Échéance \d+/).size
  end

  # L'email dit la même chose que l'écran : une tâche terminée n'y est plus.
  test "une tâche terminée ne figure pas dans l'email" do
    done = tache("Faite")
    done.recordable.complete!(by: @user)
    tache("Restante", due_on: Date.current)
    @user.update!(weekly_tasks_email_enabled: true)

    body = MyTasksMailer.weekly(@user).html_part.body.to_s
    assert_match "Restante", body
    assert_no_match(/Faite/, body)
  end

  # Le bornage vaut aussi hors écran : un email est le pire endroit où faire
  # fuiter un titre, puisqu'il quitte l'application.
  test "l'email ne sort pas de ce que la personne a le droit de voir" do
    closed = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle",
                            access: "invite_only", creator: users(:two))
    todoset = closed.install_tool!(kind: "todoset", name: "À faire", creator: users(:two)).root_recording
    secret = Recording.compose!(bucket: closed, creator: users(:two), parent: todoset,
                                 recordable: Todo.new(due_on: Date.current), title: "Secrète")
    secret.recordable.assignees << @user
    Membership.find_by(user: @user, hub: @hub).update_column(:role, "member")
    tache("Visible", due_on: Date.current)
    @user.update!(weekly_tasks_email_enabled: true)

    body = MyTasksMailer.weekly(@user).html_part.body.to_s
    assert_match "Visible", body
    assert_no_match(/Secrète/, body)
  end

  # Trouvé en LISANT l'email rendu, pas en lisant le code : la signature sortait
  # « Bee &amp; My Semisto ». La chaîne portait déjà `&amp;` en YAML, qu'ERB
  # échappait une seconde fois. Le résumé quotidien l'envoie comme ça depuis
  # qu'il existe.
  test "la signature n'est pas doublement échappée" do
    tache("Une tâche")
    @user.update!(weekly_tasks_email_enabled: true)

    body = MyTasksMailer.weekly(@user).html_part.body.to_s
    assert_no_match(/&amp;amp;/, body, "le lecteur verrait « Bee &amp; My Semisto »")
    assert_match "Bee &amp; My Semisto", body
  end

  # Et le résumé quotidien, qui partage la même signature. Depuis #803 il parle de
  # l'activité de la VEILLE : sans activité datée d'hier, il n'y a pas de mail à
  # lire — la notification, elle, ne le déclenche plus.
  test "le résumé quotidien non plus" do
    view = tache("Vue")
    Notification.create!(recipient: @user, actor: users(:two), recording: view, kind: "comment")
    view.record_event!(actor: users(:two), action: "created")
    eve = Time.zone.yesterday
    Event.update_all(created_at: Time.zone.local(eve.year, eve.month, eve.day, 12, 0))

    body = DigestMailer.daily(@user).html_part.body.to_s
    assert_no_match(/&amp;amp;/, body)
  end

  # L'écran et l'email lisent la MÊME requête : réécrite d'un côté, elle aurait
  # dérivé de l'autre au premier changement.
  test "l'écran et l'email disent la même chose" do
    tache("Tailler les pommiers")
    tache("Commander les greffons", due_on: Date.current + 3)

    get my_tasks_path(ancienne: 1)
    has_l_screen = css_select("[data-testid=my-task]").size
    by_query = MyTasksQuery.new(@user, @hub).open_recordings.size

    assert_equal by_query, has_l_screen
    assert_equal 2, by_query
  end

  private

  def tache(title, due_on: nil)
    recording = Recording.compose!(bucket: @projet, creator: @user, parent: @selected_list,
                                   recordable: Todo.new(due_on: due_on), title: title)
    recording.recordable.assignees << @user
    recording
  end
end
