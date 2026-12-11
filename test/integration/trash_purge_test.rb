require "test_helper"

# Purge de la corbeille à 30 jours (SEQUENCING 1.8 « archive-corbeille(+purge
# 30 j) », loop autonome itération 2). La corbeille est un filet, pas une
# archive : ce qui y dort au-delà du délai part pour de bon — sinon « mettre à
# la corbeille » est un mensonge de vocabulaire (rien ne part jamais) et la
# base grossit sans fin. Le délai est celui que le PLAN a commis (30 j) ; le
# leur exact (art. 1133) n'est pas re-vérifié — écart consigné.
#
# Le piège que le rouge de ce fichier a montré : deux FK vers `recordings`
# (`notifications`, `bubble_ups`) n'étaient couvertes par AUCUN `dependent:` —
# aucun chemin ne détruisait un Recording jusqu'ici (l'API `destroy` fait
# `trash!`), la purge est le premier. Sans les `dependent: :destroy`, le job
# crashe en PG::ForeignKeyViolation sur le premier recording notifié.
# (`folder_expansions` du schema.rb est un FANTÔME de la DB dev partagée —
# aucune migration ne la crée, la table n'existe pas en prod.)
class TrashPurgeTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    [ @user, @autre ].each { |u| @project.project_memberships.create!(user: u) }
    @board = @project.install_tool!(kind: "message_board", name: "Messages", creator: @user).root_recording
  end

  def compose_message(title: "Compte-rendu")
    Recording.compose!(bucket: @project, creator: @user, parent: @board,
                       recordable: Message.new(body: "<div>Corps</div>"), title: title)
  end

  test "une corbeille de plus de 30 jours est détruite — sous-arbre, recordable et annexes compris" do
    message = compose_message
    commentaire = Recording.compose!(bucket: @project, creator: @user, parent: message,
                                     recordable: Comment.new(body: "Vu !"), title: nil)
    Boost.create!(boostable: message, booster: @autre, content: "🎉")
    # La FK sans dependent — le cœur du rouge : une notification pointe le
    # recording (le bubble-up, son voisin, a disparu le 2026-11-16).
    message.notify!(kind: "comment", actor: @autre, recipients: [ @user ])
    message_id = message.id

    message.trash!
    message.update!(trashed_at: 31.days.ago)

    assert_difference -> { Recording.count }, -2 do
      TrashPurgeJob.perform_now
    end
    assert_not Recording.exists?(message_id), "le recording jeté est parti"
    assert_not Recording.exists?(commentaire.id), "son sous-arbre part avec lui"
    assert_not Message.exists?(message.recordable_id), "le recordable aussi"
    assert_empty Notification.where(recording_id: message_id), "les notifications qui le pointaient aussi"
  end

  test "à 29 jours, rien ne bouge — la corbeille reste un filet" do
    message = compose_message
    message.trash!
    message.update!(trashed_at: 29.days.ago)

    assert_no_difference -> { Recording.count } do
      TrashPurgeJob.perform_now
    end
    assert Recording.exists?(message.id)
  end

  test "l'archivé et l'actif ne sont jamais purgés, quel que soit leur âge" do
    archive = compose_message(title: "Vieille archive")
    archive.archive!
    archive.update!(archived_at: 100.days.ago, created_at: 100.days.ago)
    actif = compose_message(title: "Toujours là")
    actif.update!(created_at: 100.days.ago)

    assert_no_difference -> { Recording.count } do
      TrashPurgeJob.perform_now
    end
    assert Recording.exists?(archive.id)
    assert Recording.exists?(actif.id)
  end

  # ── #807 — les PROJETS corbeillés partent au même délai ─────────────────────
  test "un projet à la corbeille depuis plus de 30 jours est détruit avec son contenu" do
    message = compose_message(title: "À emporter")
    outil_id = @project.tools.first.id
    @project.trash!
    @project.update!(trashed_at: 40.days.ago)

    assert_difference -> { Project.count }, -1 do
      TrashPurgeJob.perform_now
    end
    assert_not Project.exists?(@project.id)
    assert_not Recording.exists?(message.id), "le contenu part avec son projet"
    assert_not Tool.exists?(outil_id), "ses outils aussi"
  end

  test "un projet corbeillé depuis moins de 30 jours reste" do
    @project.trash!
    @project.update!(trashed_at: 3.days.ago)

    assert_no_difference -> { Project.count } do
      TrashPurgeJob.perform_now
    end
    assert Project.exists?(@project.id)
  end

  test "un projet ARCHIVÉ n'est jamais purgé, même très vieux" do
    @project.archive!
    @project.update!(created_at: 200.days.ago)

    assert_no_difference -> { Project.count } do
      TrashPurgeJob.perform_now
    end
    assert Project.exists?(@project.id)
  end

  # La seule exception, et elle est délibérée : détruire un projet qui porte des
  # écritures fausserait les livres — et `expense_allocations.project_id` est NOT
  # NULL, donc on ne peut même pas se contenter de délier. Il reste à la
  # corbeille, restaurable, plutôt que de disparaître en emportant la compta.
  test "un projet qui porte de la comptabilité n'est PAS purgé" do
    @project.trash!
    @project.update!(trashed_at: 90.days.ago)
    Revenue.create!(hub: @hub, project: @project, structure: structures(:semisto_asbl),
                    name: "Facture d'acompte", date: Date.current, status: "confirmed",
                    payment_method: "bank_transfer", vat_rate: "21",
                    amount_excl_vat_cents: 120_000, category: "Prestation de design")

    assert_no_difference -> { Project.count } do
      TrashPurgeJob.perform_now
    end
    assert Project.exists?(@project.id)
    assert_not @project.reload.purgeable?
  end

  # ── #1381 — un contact inscrit ne part pas, et un échec ne bloque plus rien ──
  #
  # Du 2026-09-08 au 2026-09-23, la purge est tombée CHAQUE NUIT (Sentry
  # TERRANOVA-2026-12) sur un seul contact corbeillé encore référencé par des
  # inscriptions Academy : `PG::ForeignKeyViolation` sur
  # `participants_contact_id_fkey`, et comme rien n'était rattrapé, ni les
  # recordings suivants ni les projets n'étaient plus jamais purgés.

  def contact_a_la_corbeille(jours:, inscriptions: 0, prenom: "Léa")
    contact = @hub.contacts.create!(kind: "person", first_name: prenom, last_name: "Inscrite")
    inscriptions.times { Participant.create!(contact: contact) }
    contact.recording.trash!
    contact.recording.update!(trashed_at: jours.days.ago)
    contact
  end

  def projet_purgeable_a_la_corbeille
    projet = Project.create!(hub: @hub, name: "Cercle dissous", kind: "circle", creator: @user)
    projet.trash!
    projet.update!(trashed_at: 40.days.ago)
    projet
  end

  test "ISC-1471/1472 — un contact inscrit reste à la corbeille, et la purge passe quand même tout le reste" do
    # Le contact est posé EN PREMIER : son recording précède le message dans le
    # `find_each` (ordre des ids), exactement la configuration de la prod.
    contact = contact_a_la_corbeille(jours: 31, inscriptions: 1)
    participant = contact.participants.first
    message = compose_message(title: "Jeté après le contact")
    message.trash!
    message.update!(trashed_at: 31.days.ago)
    projet = projet_purgeable_a_la_corbeille
    assert_operator contact.recording.id, :<, message.id

    assert_nothing_raised { TrashPurgeJob.perform_now }

    assert Contact.exists?(contact.id), "le contact inscrit n'est pas détruit"
    assert Participant.exists?(participant.id), "son inscription non plus"
    assert_equal "trashed", contact.recording.reload.status, "il reste à la corbeille, restaurable"
    assert_not Recording.exists?(message.id), "le recording suivant est purgé"
    assert_not Project.exists?(projet.id), "purge_projects est atteint"
  end

  test "ISC-1471 — Contact#purgeable? suit ses inscriptions, et le contact reste restaurable" do
    contact = contact_a_la_corbeille(jours: 31, inscriptions: 2)
    assert_not contact.purgeable?

    TrashPurgeJob.perform_now
    contact.recording.reload.restore!
    assert_equal "active", contact.recording.reload.status

    contact.participants.destroy_all
    assert contact.reload.purgeable?
  end

  test "ISC-1474 — un contact corbeillé SANS inscription part toujours à 30 jours" do
    contact = contact_a_la_corbeille(jours: 31)
    recording_id = contact.recording.id

    TrashPurgeJob.perform_now

    assert_not Contact.exists?(contact.id)
    assert_not Recording.exists?(recording_id)
  end

  test "ISC-1472 — l'échec d'UN élément est rapporté avec son type et son id, et la purge continue" do
    fautif = compose_message(title: "Fautif")
    suivant = compose_message(title: "Suivant")
    [ fautif, suivant ].each do |r|
      r.trash!
      r.update!(trashed_at: 31.days.ago)
    end
    projet = projet_purgeable_a_la_corbeille

    rapports = avec_destroy_qui_leve(fautif.id) do
      capture_error_reports(ActiveRecord::InvalidForeignKey) do
        assert_nothing_raised { TrashPurgeJob.perform_now }
      end
    end

    assert_equal 1, rapports.size, "un rapport, un seul"
    rapport = rapports.first
    assert rapport.handled
    assert_equal "Recording", rapport.context[:element_type]
    assert_equal fautif.id, rapport.context[:element_id]
    assert_equal "Message", rapport.context[:recordable_type]
    assert Recording.exists?(fautif.id), "l'élément fautif reste intact, retenté la nuit suivante"
    assert_not Recording.exists?(suivant.id), "l'élément suivant est purgé"
    assert_not Project.exists?(projet.id), "les projets aussi"
  end

  test "ISC-1472 — un PROJET qui échoue n'empêche pas les autres projets de partir" do
    fautif = projet_purgeable_a_la_corbeille
    suivant = projet_purgeable_a_la_corbeille
    original = Project.instance_method(:destroy)
    assert_not Project.instance_methods(false).include?(:destroy), "Project ne redéfinit pas destroy"

    Project.define_method(:destroy) do
      id == fautif.id ? raise(ActiveRecord::InvalidForeignKey, "FK simulée") : original.bind_call(self)
    end
    begin
      assert_error_reported(ActiveRecord::InvalidForeignKey) { TrashPurgeJob.perform_now }
    ensure
      Project.send(:remove_method, :destroy)
    end

    assert Project.exists?(fautif.id)
    assert_not Project.exists?(suivant.id)
  end

  # Un rapport `Rails.error` n'atteint Sentry que si sentry-rails s'abonne au
  # rapporteur — ce qu'il ne fait PAS par défaut (`register_error_subscriber`
  # vaut false dans sentry-rails 7). Sans cette ligne, l'échec rattrapé par la
  # purge serait un échec silencieux en prod.
  test "ISC-1472 — ce que Rails.error rapporte part bien à Sentry" do
    initialiseur = Rails.root.join("config/initializers/sentry.rb").read
    assert_match(/^\s*config\.rails\.register_error_subscriber = true$/, initialiseur)
  end

  # Fait lever `destroy` pour UN recording — celui dont l'id est donné — et
  # laisse les autres se détruire normalement. Posé puis retiré sur la classe :
  # `find_each` rend des instances neuves, qu'aucun stub d'objet n'atteindrait.
  def avec_destroy_qui_leve(recording_id)
    assert_not Recording.instance_methods(false).include?(:destroy), "Recording ne redéfinit pas destroy"
    original = Recording.instance_method(:destroy)
    Recording.define_method(:destroy) do
      id == recording_id ? raise(ActiveRecord::InvalidForeignKey, "FK simulée") : original.bind_call(self)
    end
    yield
  ensure
    Recording.send(:remove_method, :destroy) if Recording.instance_methods(false).include?(:destroy)
  end

  test "ISC-1473 — la corbeille du hub dit qu'un contact inscrit est conservé, et pourquoi" do
    inscrit = contact_a_la_corbeille(jours: 3, inscriptions: 2, prenom: "Inès")
    libre = contact_a_la_corbeille(jours: 3, prenom: "Luc")

    # L'écran React lit cette corbeille sur l'API ; la page v1 n'est plus qu'une porte vers lui.
    get hub_settings_trash_path
    assert_redirected_to "/app/hub/reglages/trash"

    get "/api/v1/my/hub/reglages/trash"
    assert_response :success
    items = JSON.parse(response.body).dig("hub_settings_trash", "items")
    assert_equal "conservé : lié à 2 inscriptions Academy", I18n.t("ui.hub_trash_contact_kept", count: 2)
    assert_equal "conservé : lié à 1 inscription Academy", I18n.t("ui.hub_trash_contact_kept", count: 1)
    ids = { inscrit.recording.id => I18n.t("ui.hub_trash_contact_kept", count: 2), libre.recording.id => nil }
    ids.each do |id, attendu|
      ligne = items.find { |e| e["id"] == id }
      assert ligne, "le contact ##{id} est à la corbeille du hub"
      attendu.nil? ? assert_nil(ligne["kept"], "contact ##{id}") : assert_equal(attendu, ligne["kept"], "contact ##{id}")
    end
  end

  test "le job est au battement quotidien" do
    recurring = YAML.load_file(Rails.root.join("config/recurring.yml"))
    %w[production development].each do |env|
      entree = recurring.dig(env, "trash_purge")
      assert entree, "config/recurring.yml déclare trash_purge en #{env}"
      assert_equal "TrashPurgeJob", entree["class"]
    end
  end

  test "l'écran corbeille annonce l'échéance — un filet qui expire doit le dire" do
    message = compose_message
    message.trash!
    get "/api/v1/my/projects/#{@project.id}/trash"
    assert_response :success
    assert_equal TrashPurgeJob::RETENTION.in_days.to_i, JSON.parse(response.body)["project_trash"]["retention_jours"],
      "sans l'échéance, la purge serait une surprise destructive"
  end
end
