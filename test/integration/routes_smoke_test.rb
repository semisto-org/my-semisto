require "test_helper"

# App-wide GET smoke test — the durable regression net for the "route declared
# without a working action/template" landmine class (cf. Reference/BasecampParityAudit.md,
# constat #2 : « route déclarée sans vue » → MissingTemplate/500, et #3 : clés i18n
# manquantes → « translation missing » à l'écran).
#
# It enumerates every HTML-rendering GET route, drives it AUTHENTICATED with a
# realistic world (a hub-admin + superadmin user, all interface grants, a project
# with every tool installed and one recording per recordable type, a contact, an
# academy activity, a ping, a public link) and asserts each response is neither
# 500, nor 406/MissingTemplate, nor a "translation missing" page. 2xx/3xx/404 pass.
#
# Integration (not system) on purpose: fast, deterministic, CI-friendly. It proves
# the ROUTE resolves and RENDERS — visual parity lives in the *_parity system tests.
#
# Coverage is explicit: routes we can't reasonably parameterize, or that are known
# broken and owned by Michael's UI backlog, are SKIPPED with a documented reason in
# EXCLUDED_ACTIONS / KNOWN_BROKEN below — never a fake "all green".
class RoutesSmokeTest < ActionDispatch::IntegrationTest
  # Known-broken GET routes deliberately kept OUT of the sweep above, each a
  # documented FINDING for Michael (see the PR body). The guard test below asserts
  # each still returns exactly its recorded broken status — so if any gets built or
  # starts crashing, CI tells us to revisit instead of silently drifting.
  #
  #   action => [expected_status, reason]
  #
  # 404 = declared route whose controller ACTION does not exist (Rails maps
  #       AbstractController::ActionNotFound → :not_found). Two of these are LINKED
  #       from real UI (EverythingHelper + RecordingRouting) → reachable dead links.
  # 406 = action exists but has NO template (MissingTemplate) for a non-trivial,
  #       currently-unlinked management page.
  # NB — uploads#show and cloud_links#show were promoted OUT of this list once
  # built (ISC-151/152, issue #9); chatbots#index followed (#247) and
  # vaults#download closed the list (#250): they now render and are exercised
  # by the sweep (route_checks) below, so their former dead-link status is gone.
  KNOWN_BROKEN = {}.freeze

  setup do
    @user  = users(:one)         # admin of Wallonie
    @two   = users(:two)         # member of Wallonie (for pings)
    @hub   = hubs(:wallonie)
    @other_hub = hubs(:catalunya)

    @user.update!(superadmin: true) # reach /network + network/hubs

    sign_in_as @user
    post switch_hub_path(@hub)

    # Every constellation interface grant (hub-scoped ones on Wallonie; planto global).
    %w[administratio contacto conceptio academio].each do |iface|
      InterfaceGrant.create!(user: @user, interface: iface, hub: @hub)
    end
    InterfaceGrant.create!(user: @user, interface: "planto") # global → hub must be nil

    build_project_world
    build_academy_world
    build_hub_level_records
  end

  # ── The sweep ──────────────────────────────────────────────────────────────
  test "every HTML GET route renders without 500, 406/MissingTemplate, or translation-missing" do
    checks = route_checks
    assert checks.size >= 60, "expected to exercise a broad set of routes, only built #{checks.size}"

    failures = []
    checks.each do |label, path|
      begin
        get path
      rescue => e
        failures << "#{label} (#{path}) → RAISED #{e.class}: #{e.message.lines.first&.strip}"
        next
      end
      status = response.status
      body = response.media_type == "text/html" ? response.body : ""
      if status == 500
        failures << "#{label} (#{path}) → 500 Internal Server Error"
      elsif status == 406
        failures << "#{label} (#{path}) → 406 Not Acceptable (MissingTemplate)"
      elsif body.include?("translation missing") || body.include?("translation_missing")
        snippet = body[/translation[ _]missing[^"<\n]{0,80}/i]
        failures << "#{label} (#{path}) → translation missing: #{snippet}"
      end
    end

    assert failures.empty?, "Smoke test found #{failures.size} broken route(s):\n" + failures.join("\n")
  end

  # A guard so the KNOWN_BROKEN list can't silently rot: each entry must still
  # return EXACTLY its recorded broken status. If one gets built (200/302) it must
  # be promoted into the sweep; if one starts crashing (500) it must be fixed —
  # either way this test fails loudly instead of the hole drifting unnoticed.
  test "known-broken routes still return their recorded broken status" do
    drift = []
    KNOWN_BROKEN.each do |action, (expected, _reason)|
      path =
        case action
        when "uploads#show"     then upload_path(@upload)
        when "cloud_links#show" then cloud_link_path(@cloud_link)
        end
      get path
      actual = response.status
      drift << "#{action}: expected #{expected}, got #{actual}" unless actual == expected
    rescue AbstractController::ActionNotFound, ActionController::RoutingError => e
      drift << "#{action}: raised #{e.class} (route/action removed — update KNOWN_BROKEN)"
    end
    assert drift.empty?,
      "KNOWN_BROKEN drift — a documented finding changed status. Promote it into route_checks " \
      "(now working) or fix it (now crashing):\n" + drift.join("\n")
  end

  # Epic #1014 (ISC-846/847) — CE QUI A DÉMÉNAGÉ N'A PLUS D'URL À L'ANCIENNE
  # ADRESSE, et c'est voulu : décision Michael du 2026-09-01, aucune redirection
  # de compatibilité (l'usage était encore confidentiel). Le balayage ci-dessus
  # prouve que les NOUVELLES portes rendent ; celui-ci prouve que les anciennes
  # sont bien MORTES — sans quoi une route laissée derrière servirait encore les
  # écrans du grant, et personne ne s'en apercevrait.
  #
  # Depuis la phase 4 (ISC-848), l'ÉDITEUR y est aussi : il était le dernier
  # écran par design de la lentille. Plus rien ne subsiste sous
  # `/conceptio/designs/:id/`.
  ROUTES_DEMENAGEES = [
    # Phase 2 (ISC-846) — l'amont.
    [ :get,   "analysis" ], [ :patch, "site_analysis" ], [ :patch, "interview" ],
    [ :post,  "methodology_items" ], [ :post, "observation_notes" ], [ :post, "soil_samples" ],
    # Phase 3 (ISC-847) — l'aval.
    [ :get,   "quotes" ], [ :post, "quotes" ], [ :get, "quotes/new" ], [ :get, "quotes/1" ],
    [ :post,  "quotes/1/new_version" ], [ :post, "quotes/1/lines" ],
    [ :get,   "worksite_photos" ], [ :patch, "worksite_photos" ],
    [ :get,   "worksite_photos/thumbnail/abc" ], [ :get, "worksite_photos/video/abc" ],
    [ :get,   "follow_up" ], [ :patch, "follow_up" ], [ :post, "follow_up_entries" ],
    [ :get,   "plan.pdf" ], [ :get, "palette_export" ], [ :get, "planting_export" ],
    # Phase 4 (ISC-848) — l'éditeur. Il est devenu
    # `/projects/:project_id/conception/editor`.
    [ :get,   "conception" ]
  ].freeze

  # Phase 4 (ISC-848) — LES GESTES DU CANVAS, montés à PLAT sous `/conceptio/…`
  # et non sous `/conceptio/designs/:id/…` : ils recevaient leur design par
  # paramètre. Ils vivent désormais sous `/conception/…`, gardés par
  # « recording + projet » et non plus par le grant de la lentille.
  GESTES_CANVAS_DEMENAGES = [
    [ :post,   "patches" ], [ :get, "patches/1" ], [ :patch, "patches/1" ], [ :delete, "patches/1" ],
    [ :post,   "canvas_features" ], [ :get, "canvas_features/1" ],
    [ :post,   "sketch_layers" ], [ :patch, "sketch_layers/1" ],
    [ :post,   "surveys" ],
    [ :post,   "patch_items" ], [ :patch, "patch_items/1" ],
    [ :patch,  "palette_items/1" ], [ :get, "palette_items/1/variety" ],
    [ :post,   "plant_markers" ], [ :get, "plant_markers/1" ],
    [ :delete, "plant_markers/destroy_all" ],
    [ :patch,  "data_layers" ],
    [ :get,    "versions" ], [ :post, "versions" ], [ :post, "versions/1/restore" ],
    [ :patch,  "role" ],
    [ :get,    "annotations" ], [ :post, "annotations" ], [ :get, "annotations/1" ],
    [ :get,    "nursery" ], [ :post, "nursery" ]
  ].freeze

  test "les gestes du canvas n'existent plus sous /conceptio" do
    survivants = GESTES_CANVAS_DEMENAGES.filter_map do |method, suffixe|
      chemin = "/conceptio/#{suffixe}"
      Rails.application.routes.recognize_path(chemin, method: method)
      "#{method.to_s.upcase} #{chemin}"
    rescue ActionController::RoutingError
      nil
    end

    assert_empty survivants,
      "ces gestes du canvas survivent sous la lentille — ils vivent sous `/conception/…` (ISC-848)"
  end

  # …et le nouveau domicile répond : le même balayage, à la nouvelle adresse.
  # Une liste qui prouve la DISPARITION sans prouver l'ARRIVÉE laisserait passer
  # un déménagement où rien n'arrive.
  test "les gestes du canvas répondent sous /conception" do
    manquants = GESTES_CANVAS_DEMENAGES.filter_map do |method, suffixe|
      chemin = "/conception/#{suffixe}"
      Rails.application.routes.recognize_path(chemin, method: method)
      nil
    rescue ActionController::RoutingError
      "#{method.to_s.upcase} #{chemin}"
    end

    assert_empty manquants, "ces gestes du canvas n'ont pas de route à leur nouvelle adresse (ISC-848)"
  end

  test "l'éditeur répond sous le projet" do
    assert_equal({ controller: "projects/conception_editors", action: "show",
                   project_id: @project.id.to_s },
                 Rails.application.routes.recognize_path(
                   "/projects/#{@project.id}/conception/editor", method: :get
                 ))
  end

  test "les routes déménagées dans l'outil « Conception » n'existent plus sous /conceptio" do
    survivantes = ROUTES_DEMENAGEES.filter_map do |method, suffixe|
      chemin = "/conceptio/designs/#{@project.id}/#{suffixe}"
      Rails.application.routes.recognize_path(chemin, method: method)
      "#{method.to_s.upcase} #{chemin}"
    rescue ActionController::RoutingError
      nil
    end

    assert_empty survivantes,
      "ces routes de la lentille survivent au déménagement de l'epic #1014 — " \
      "il ne doit rester AUCUNE porte sous `/conceptio/designs/:id/` hors l'éditeur"
  end

  private

  # The list of [label, path] pairs actually exercised by the sweep. Kept explicit
  # (not auto-derived) so every parameterized route is fed a real record and every
  # omission is a conscious, documented decision.
  def route_checks
    [
      # ── Global / account ──
      [ "root",                    root_path(ancienne: 1) ],
      [ "projects#index",          projects_path(ancienne: 1) ],
      [ "projects#new",            new_project_path(return_to: "conceptio") ], # sans return_to, la page est celle de l'app React
      [ "hubs#index",              hubs_path(ancienne: 1) ],
      [ "mentions#index",          mentions_path ],
      [ "account#show",            account_path ],
      [ "account#password",        password_account_path ],
      [ "account#language",        language_account_path ],
      [ "account#preferences",     preferences_account_path ],
      [ "account#notifications",   notifications_account_path ],
      [ "my_timesheets#index",     my_timesheets_path(ancienne: 1) ],
      [ "my_bookmarks#index",      my_bookmarks_path(ancienne: 1) ],
      [ "my_tasks#index",          my_tasks_path(ancienne: 1) ],
      [ "notes#show",              my_notes_path(ancienne: 1) ],
      [ "drafts#index",            drafts_path(v1: 1) ],
      [ "boosts#index",            boosts_path(ancienne: 1) ],
      [ "notifications#index",     notifications_path ],
      [ "activity#index",          activity_path ],
      [ "reports#index",           reports_path(ancienne: 1) ],
      [ "everything#index",        everything_path(ancienne: 1) ],
      [ "search#index",            search_path(ancienne: 1) ],
      [ "calendar#index",          calendar_path(ancienne: 1) ],
      [ "calendar#new_event",      new_calendar_event_path(ancienne: 1) ],
      [ "calendar#ical",           calendar_feed_path ],

      # ── Project + tools ──
      [ "projects#show",           project_path(@project) ],
      [ "projects#trash",          trash_project_path(@project) ],
      [ "projects#archived",       archived_project_path(@project) ],
      [ "projects/people#show",    project_people_path(@project) ],
      [ "reporting#show",          project_reporting_path(@project) ],

      [ "message_boards#show",     message_board_path(@board, ancienne: 1) ],
      [ "messages#new",            new_message_board_message_path(@board) ],
      [ "messages#show",           message_path(@message) ],
      # Les pages v1 d'un message d'un projet ordinaire redirigent vers l'app React (#293) : celles d'une
      # session Academy restent servies, et c'est leur gabarit que le balayage rend.
      [ "messages#new (Academy)",  new_message_board_message_path(@activity_board) ],
      [ "messages#show (Academy)", message_path(@activity_message) ],

      [ "todosets#show",           todoset_path(@todoset, ancienne: 1) ],
      [ "hill_charts#composer",    hill_chart_composer_path(@todoset) ],
      [ "hill_charts#history",     hill_chart_history_path(@todoset) ],
      [ "hill_chart_snapshots#show", hill_chart_snapshot_path(@snapshot) ],
      [ "todos#show",              todo_path(@todo) ],

      [ "card_tables#show",        card_table_path(@card_table) ],
      [ "card_columns#show",       card_column_path(@card_column) ],
      [ "cards#new",               new_card_column_card_path(@card_column) ],
      [ "cards#show",              card_path(@card) ],
      [ "cards#edit",              edit_card_path(@card) ],

      [ "vaults#show",             vault_path(@vault, ancienne: 1) ],
      [ "documents#new",           new_vault_document_path(@vault) ],
      [ "cloud_links#new",         new_vault_cloud_link_path(@vault) ],
      [ "documents#show",          document_path(@document) ],
      # Les pages v1 d'un document d'un projet ordinaire redirigent vers l'app React (#294) : celles d'une
      # session Academy restent servies, et c'est leur gabarit que le balayage rend.
      [ "documents#new (Academy)",  new_vault_document_path(@activity_vault) ],
      [ "documents#show (Academy)", document_path(@activity_document) ],
      [ "documents#edit",          edit_document_path(@document) ],
      # La page v1 d'un fichier redirige vers l'app React (lot 5) ; `?ancienne=1` la garde servie
      # (notes à pièce jointe, remplacement de plus de 100 Mo) : c'est elle que le balayage rend.
      [ "uploads#show",            upload_path(@upload, ancienne: 1) ], # ISC-151/152 : file page (built)
      [ "cloud_links#show",        cloud_link_path(@cloud_link) ], # ISC-152 : cloud-link page (built)

      [ "schedules#show",          schedule_path(@schedule) ],
      [ "schedules#ical",          ical_schedule_path(@schedule) ],
      [ "schedule_entries#new",    new_schedule_schedule_entry_path(@schedule, ancienne: 1) ],
      [ "schedule_entries#edit",   edit_schedule_entry_path(@schedule_entry, ancienne: 1) ],

      [ "questionnaires#show",     questionnaire_path(@questionnaire) ],
      [ "questions#show",          question_path(@question) ],

      # campfires#show et pings#show/files/index sont retirés (2026-12) : leurs
      # adresses redirigent vers la Messagerie (retrait_campfire_pings_test).
      # chatbots#index (#247) est en React depuis 2026-12 : `/campfires/:id/chatbots`
      # mène à `/app/chats/:id/chatbots` (chatbots_web_test le garde).

      [ "inboxes#show",            inbox_path(@inbox) ],
      [ "inbox_forwards#show",     inbox_forward_path(@forward) ],

      [ "participant_lists#show",  participant_list_path(@participant_list) ],
      [ "palettes#show",           palette_path(@palette) ],
      [ "concepts#show",           concept_path(@plan) ],

      # ── Hub settings ──
      [ "hub_settings/dashboard#index",       hub_settings_root_path(ancienne: 1) ],
      [ "hub_settings/people#index",          hub_settings_people_path ],
      [ "hub_settings/poles#index",           hub_settings_poles_path ],
      [ "hub_settings/api_tokens#index",      hub_settings_api_tokens_path ],
      [ "hub_settings/nova_skill_repos#index", hub_settings_nova_skill_repos_path ],
      # La conso Nova est en React depuis 2026-12 : ses adresses v1 redirigent
      # vers `/app/hub/settings/nova-usage` (adminland_multihub_split_test).

      # ── Adminland ──
      [ "adminland/dashboard#index",   adminland_root_path ],
      [ "hub_settings/groups#index",   hub_settings_groups_path ],
      [ "adminland/templates#index",   hub_settings_templates_path ],
      [ "adminland/templates#archived", archived_hub_settings_templates_path ],

      # ── Constellation interfaces (grant/superadmin gated) ──
      [ "administratio/home#index",    administratio_root_path ],
      [ "conceptio/home#index",        conceptio_root_path ],
      [ "planto/home#index",           planto_root_path ],
      [ "contacto/home#index",         contacto_root_path ],
      [ "contacto/contacts#index",     contacto_contacts_path ],
      [ "contacto/contacts#new",       new_contacto_contact_path ],
      [ "contacto/contacts#show",      contacto_contact_path(@contact) ],
      [ "contacto/contacts#edit",      edit_contacto_contact_path(@contact) ],
      [ "contacto/merges#new",         new_contacto_merge_path ],

      # ── Academio ──
      [ "academio/home#index",         academio_root_path ],
      [ "academio/activities#index",   academio_activities_path ],
      # ISC-840 : `academio/activities#show` n'existe plus. La page de l'outil
      # « Formation » (`participant_lists#show`), ses réglages (`trainings#edit`) et
      # ses sous-pages (présences, retours, e-mails, bilan…) vivent en React :
      # leurs adresses v1 redirigent (training_tool_web_test).
      [ "academio/types#new",          new_academio_type_path ],
      [ "academio/tasks#index",        academio_tasks_path ],
      [ "academio/reporting#show",     academio_reporting_path ],
      [ "academio/locations#index",    academio_locations_path ],
      [ "academio/types#index",        academio_types_path ],

      # ── Network (superadmin) ──
      [ "network/home#index",          network_root_path ],
      [ "network/hubs#index",          network_hubs_path ],
      [ "network/hubs#new",            new_network_hub_path ],
      [ "network/hubs#show",           network_hub_path(@other_hub) ],
      [ "network/impersonations#index", network_impersonations_path ],

      # ── Public read-only viewer (unauthenticated route, token-keyed) ──
      [ "public/recordings#show",      public_recording_path(@public_link.token) ]
    ]
  end

  # ── World builders ───────────────────────────────────────────────────────
  def build_project_world
    @project = Project.create!(hub: @hub, name: "Jardin-forêt école", kind: "design", creator: @user)
    @project.project_memberships.create!(user: @user)

    @board    = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @todoset  = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @card_table = @project.install_tool!(kind: "card_table", name: "Card Table", creator: @user).root_recording
    @vault    = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    @questionnaire = @project.install_tool!(kind: "questionnaire", name: "Check-ins", creator: @user).root_recording
    @campfire = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user).root_recording
    @inbox    = @project.install_tool!(kind: "inbox", name: "Email Forwards", creator: @user).root_recording
    @participant_list = @project.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @palette  = @project.install_tool!(kind: "palette", name: "Palette végétale", creator: @user).root_recording
    @plan     = @project.install_tool!(kind: "plan", name: "Plan", creator: @user).root_recording

    @message  = compose(Message.new, "Réunion budget", parent: @board)
    @todo     = compose(Todo.new, "Planter les fruitiers", parent: @todoset)
    @card_column = @card_table.children.where(recordable_type: "CardColumn").order(:position).first
    @card     = compose(Card.new, "Commander les plants", parent: @card_column)
    @document = compose(Document.new, "Charte du jardin", parent: @vault)
    @question = compose(Question.new(frequency: "weekly"), "Comment ça va ?", parent: @questionnaire)
    @forward  = compose(InboxForward.new(subject: "Devis fournisseur"), "Devis fournisseur", parent: @inbox)
    @schedule_entry = compose(
      ScheduleEntry.new(starts_at: 3.days.from_now.change(hour: 10), ends_at: 3.days.from_now.change(hour: 12), location: "Serre"),
      "Session — Taille des fruitiers", parent: @schedule
    )
    @snapshot = compose(HillChartSnapshot.new(positions: {}), "État Hill Chart", parent: @todoset)

    # Upload + CloudLink exist so the Everything page / spine render their links
    # (their show pages are KNOWN_BROKEN and are not fetched by the sweep).
    @upload = compose(Upload.new, "Échantillon", parent: @vault)
    @upload.recordable.file.attach(
      io: StringIO.new("hello"), filename: "sample.txt", content_type: "text/plain"
    )
    @cloud_link = compose(
      CloudLink.new(url: "https://drive.google.com/file/d/abc", service: "google_drive"),
      "Doc partagé", parent: @vault
    )

    # A hub-level Folder (grouping of projects) : sa page v1 redirige vers l'écran React, hors balayage.
    @folder = @hub.folders.create!(name: "Dossier maraîchage", color: "#3B7A57")
    @project.update!(folder: @folder)
  end

  def build_academy_world
    @activity = Project.create!(hub: @hub, name: "Formation taille douce", kind: "academy", creator: @user)
    @activity.project_memberships.create!(user: @user)
    @training = @activity.participant_list_root(creator: @user) # l'outil « Formation »
    @activity_board = @activity.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @activity_message = compose(Message.new, "Infos pratiques", parent: @activity_board, bucket: @activity)
    @activity_vault = @activity.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    @activity_document = compose(Document.new, "Programme", parent: @activity_vault, bucket: @activity)
    sched = @activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    compose(
      ScheduleEntry.new(starts_at: 5.days.from_now.change(hour: 9), ends_at: 5.days.from_now.change(hour: 17), location: "Verger"),
      "Séance 1 — Sécateur", parent: sched, bucket: @activity
    )
  end

  def build_hub_level_records
    @contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Dupont", email: "lea@example.com")
    @ping = PingConversation.one_on_one(hub: @hub, users: [ @user, @two ])
    @public_link = @document.build_public_link(creator: @user, active: true)
    @public_link.save!
  end

  # Compose a recording (mirrors the helper used across the web tests). Sets a body
  # when the recordable supports one, so list/detail views have content to render.
  def compose(recordable, title, parent:, bucket: @project, creator: @user)
    rec = Recording.compose!(bucket: bucket, creator: creator, parent: parent, recordable: recordable, title: title)
    rec.recordable.update!(body: title) if rec.recordable.respond_to?(:body)
    rec
  end
end
