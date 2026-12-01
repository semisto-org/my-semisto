require "test_helper"

# #1140 — POINTER LES HEURES DE TOUS LES PARTICIPANTS, depuis la page de la
# réunion. Ce que ce banc tient :
#   • QUI voit le geste — un organisateur, son repli (créateur, admin du hub) ;
#     un simple participant et Nova ne le voient pas et ne l'appellent pas ;
#   • QUAND — jamais avant la fin (D9), ni pendant ;
#   • les DÉFAUTS de la modale : cochés (présences puis invités), durée
#     préremplie au quart d'heure, note = titre de la réunion, doublon marqué ;
#   • l'ÉCRITURE : une ligne exacte par personne, tout ou rien, et le bon JOUR
#     dans le fuseau du hub (la prod tourne en UTC).
class ScheduleEntryGroupTimesheetsTest < ActionDispatch::IntegrationTest
  setup do
    @orga = users(:one)      # admin du hub
    @invite = users(:two)    # membre simple — borne les tests d'accès
    @hub = hubs(:wallonie)
    @tiers = User.create!(email_address: "trois@example.com", full_name: "Trois Aulne", password: "password")
    Membership.find_or_create_by!(user: @tiers, hub: @hub) { |m| m.role = "member" }

    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga,
                               time_tracking_enabled: true)
    [ @orga, @invite, @tiers ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @recording = composer_reunion
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id, @invite.id, @tiers.id ])
  end

  # Une réunion de 2 h 30 (150 min), la semaine dernière, déjà terminée.
  def composer_reunion(starts_at: 7.days.ago.change(hour: 9, min: 30), ends_at: 7.days.ago.change(hour: 12, min: 0),
                       all_day: false, titre: "Semisto Day — automne", ended: true)
    rec = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
                             recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at, all_day: all_day),
                             title: titre)
    rec.recordable.update!(meeting_started_at: starts_at, meeting_ended_at: ends_at) if ended
    rec
  end

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def lignes_du_projet
    Timesheet.joins(:recording).where(recordings: { bucket_id: @project.id })
  end

  def payload(people:, hours: "2.5", description: "Semisto Day — automne")
    { hours: hours, description: description,
      people: people.to_h { |id, champs| [ id.to_s, { "selected" => "1" }.merge(champs) ] } }
  end

  # ── QUI, et QUAND ───────────────────────────────────────────────────────────

  test "la page offre le geste à un organisateur, et la modale s'ouvre" do
    connecter @orga
    get schedule_entry_path(@recording)
    assert_response :success
    assert_select "[data-testid=group-timesheets-open]"

    get new_schedule_entry_group_timesheet_path(@recording)
    assert_response :success
    assert_select "[data-testid=group-timesheets-modal]"
  end

  test "le repli : le créateur de l'événement et un admin du hub, sans organisateur désigné" do
    @entry.organizers = []
    connecter @orga # créateur ET admin
    get new_schedule_entry_group_timesheet_path(@recording)
    assert_response :success
  end

  test "un simple participant ne voit pas le bouton et n'ouvre pas la modale" do
    connecter @invite
    get schedule_entry_path(@recording)
    assert_response :success
    assert_select "[data-testid=group-timesheets-open]", count: 0

    get new_schedule_entry_group_timesheet_path(@recording)
    assert_response :not_found
  end

  test "Nova n'organise jamais : ni bouton ni modale, même sans organisateur désigné" do
    nova = User.create!(email_address: "nova-1140@terranova.test", full_name: "Nova", kind: "ai",
                        password: SecureRandom.hex(16))
    Membership.find_or_create_by!(user: nova, hub: @hub) { |m| m.role = "admin" }
    @entry.organizers = []
    assert_not @entry.organized_by?(nova)

    connecter nova
    get new_schedule_entry_group_timesheet_path(@recording)
    assert_response :not_found
  end

  test "avant la fin de la réunion, le geste n'existe pas" do
    rec = composer_reunion(starts_at: 3.days.from_now.change(hour: 9), ends_at: 3.days.from_now.change(hour: 12),
                           ended: false)
    rec.recordable.designate_organizers!([ @orga.id ])

    connecter @orga
    get schedule_entry_path(rec)
    assert_response :success
    assert_select "[data-testid=group-timesheets-open]", count: 0

    get new_schedule_entry_group_timesheet_path(rec)
    assert_response :not_found
  end

  # ── LES DÉFAUTS DE LA MODALE ────────────────────────────────────────────────

  test "sans présence relevée, tous les invités sont cochés" do
    connecter @orga
    get new_schedule_entry_group_timesheet_path(@recording)

    assert_select "[data-testid=group-timesheets-check-#{@invite.id}][checked]"
    assert_select "[data-testid=group-timesheets-check-#{@tiers.id}][checked]"
  end

  test "avec des présences relevées, seuls les présents sont cochés" do
    @entry.meeting_presences.create!(user: @tiers, last_seen_at: Time.current, attended_at: Time.current)

    connecter @orga
    get new_schedule_entry_group_timesheet_path(@recording)

    assert_select "[data-testid=group-timesheets-check-#{@tiers.id}][checked]"
    assert_select "[data-testid=group-timesheets-check-#{@invite.id}][checked]", count: 0
    # L'invité reste PROPOSÉ : l'union des invités et des présents, l'organisateur tranche.
    assert_select "[data-testid=group-timesheets-check-#{@invite.id}]"
  end

  test "un présent qui n'était pas invité a quand même sa ligne" do
    surprise = User.create!(email_address: "quatre@example.com", full_name: "Quatre Sureau", password: "password")
    Membership.find_or_create_by!(user: surprise, hub: @hub) { |m| m.role = "member" }
    @entry.meeting_presences.create!(user: surprise, last_seen_at: Time.current, attended_at: Time.current)

    connecter @orga
    get new_schedule_entry_group_timesheet_path(@recording)
    assert_select "[data-testid=group-timesheets-check-#{surprise.id}][checked]"
  end

  test "la durée est préremplie depuis la réunion, et la note vaut son titre" do
    connecter @orga
    get new_schedule_entry_group_timesheet_path(@recording)

    assert_equal 2.5, @entry.group_timesheet_hours
    assert_select "[data-testid=group-timesheets-hours][value=?]", "2.5"
    assert_select "[data-testid=group-timesheets-note][value=?]", "Semisto Day — automne"
  end

  test "journée entière : la durée reste vide, on n'invente rien" do
    rec = composer_reunion(starts_at: 6.days.ago.change(hour: 0), ends_at: 6.days.ago.change(hour: 23, min: 59),
                           all_day: true, titre: "Semisto Day — journée")
    rec.recordable.designate_organizers!([ @orga.id ])
    assert_nil rec.recordable.group_timesheet_hours

    connecter @orga
    get new_schedule_entry_group_timesheet_path(rec)
    assert_select "[data-testid=group-timesheets-hours]:not([value])"
  end

  test "déjà pointé à la main avec la note de la réunion : la ligne est ADOPTÉE, cochée et dite" do
    # ISC-1448/1449 — une ligne sans `schedule_entry_id` (le tiroir, ou un lot
    # d'avant la colonne) se retrouve par le repli (projet, jour, titre) : la
    # modale passe en correction, la personne est cochée — c'est SA ligne qui
    # sera corrigée — et les autres, sans ligne, partent décochés.
    Timesheet.compose_for!(project: @project, creator: @invite,
                           sheet: Timesheet.new(user: @invite, worked_on: @entry.group_timesheet_day,
                                                hours: 2.5, description: "Semisto Day — automne"))

    connecter @orga
    get new_schedule_entry_group_timesheet_path(@recording)

    assert_select "[data-testid=group-timesheets-modal][data-mode=correction]"
    assert_select "[data-testid=group-timesheets-check-#{@invite.id}][checked]"
    assert_select "[data-testid=group-timesheets-already]", text: "déjà pointé"
    assert_select "[data-testid=group-timesheets-check-#{@tiers.id}][checked]", count: 0
  end

  # ── ISC-1447 — le champ km ne se prend plus pour des heures ─────────────────

  test "ISC-1447 — le champ km porte son nom en clair, l'aide le dit, la durée vaut pour tout le monde" do
    connecter @orga
    get new_schedule_entry_group_timesheet_path(@recording)
    assert_response :success

    [ @orga, @invite, @tiers ].each do |personne|
      assert_select "[data-testid=group-timesheets-km-label-#{personne.id}]", text: "Trajet · km"
    end
    assert_select "[data-testid=group-timesheets-km-help]", text: /Kilomètres aller-retour, pas des heures/
    assert_select "label[for=group-timesheets-hours]", text: "Durée (h) — pour tout le monde"
  end

  # ── L'ÉCRITURE ──────────────────────────────────────────────────────────────

  test "trois personnes, une en Semos, des km différents : trois lignes exactes" do
    connecter @orga
    assert_difference -> { lignes_du_projet.count }, 3 do
      post schedule_entry_group_timesheet_path(@recording), params: payload(people: {
        @orga.id => { "kilometers" => "0", "billable" => "1" },
        @invite.id => { "kilometers" => "18", "billable" => "1" },
        @tiers.id => { "kilometers" => "42", "billable" => "0" }
      })
    end
    assert_response :success

    lignes = lignes_du_projet.index_by(&:user_id)
    assert_equal [ @orga.id, @invite.id, @tiers.id ].sort, lignes.keys.sort
    lignes.each_value do |ligne|
      assert_equal 2.5, ligne.hours.to_f
      assert_equal @entry.group_timesheet_day, ligne.worked_on
      assert_equal "Semisto Day — automne", ligne.description
      assert_equal @orga.id, ligne.recording.creator_id, "le lot est composé par l'organisateur"
      assert_equal @project.id, ligne.recording.bucket_id
    end
    assert_equal 18, lignes[@invite.id].kilometers
    assert_equal 42, lignes[@tiers.id].kilometers
    assert lignes[@invite.id].billable?
    assert_not lignes[@tiers.id].billable?
    assert_equal "#{@tiers.display_name} — 2.5 h", lignes[@tiers.id].recording.title
  end

  test "les décochés ne sont pas pointés" do
    connecter @orga
    assert_difference -> { lignes_du_projet.count }, 1 do
      post schedule_entry_group_timesheet_path(@recording), params: {
        hours: "2.5", description: "Semisto Day — automne",
        people: { @invite.id.to_s => { "selected" => "1" },
                  @tiers.id.to_s => { "selected" => "0", "kilometers" => "42" } }
      }
    end
    assert_equal [ @invite.id ], lignes_du_projet.pluck(:user_id)
  end

  test "une ligne invalide fait tout tomber : zéro écriture (transaction)" do
    connecter @orga
    # `hours` vaut zéro pour tout le monde : le modèle refuse la PREMIÈRE ligne
    # comme la troisième — la garde de saisie du contrôleur intercepte avant.
    assert_no_difference -> { lignes_du_projet.count } do
      post schedule_entry_group_timesheet_path(@recording),
           params: payload(hours: "0", people: { @invite.id => {}, @tiers.id => {} })
    end
    assert_response :unprocessable_content
    assert_select "[data-testid=group-timesheets-error]"
  end

  test "une note trop longue refuse le lot entier, sans écrire une seule ligne" do
    connecter @orga
    # 141 caractères : un de trop. La modale re-rend l'erreur, rien n'est écrit —
    # la borne est au MODÈLE, pas au seul `maxlength` du champ.
    assert_no_difference -> { lignes_du_projet.count } do
      post schedule_entry_group_timesheet_path(@recording),
           params: { hours: "2.5", description: "a" * 141,
                     people: { @invite.id.to_s => { "selected" => "1" }, @tiers.id.to_s => { "selected" => "1" } } }
    end
    assert_response :unprocessable_content
  end

  test "aucune personne cochée : la modale reste ouverte avec la saisie intacte" do
    connecter @orga
    assert_no_difference -> { lignes_du_projet.count } do
      post schedule_entry_group_timesheet_path(@recording),
           params: { hours: "3.25", description: "Ma note à moi",
                     people: { @invite.id.to_s => { "selected" => "0" } } }
    end
    assert_response :unprocessable_content
    assert_select "[data-testid=group-timesheets-hours][value=?]", "3.25"
    assert_select "[data-testid=group-timesheets-note][value=?]", "Ma note à moi"
  end

  test "suivi du temps coupé : la modale le dit, rien n'est créé" do
    @project.update!(time_tracking_enabled: false)
    connecter @orga

    get new_schedule_entry_group_timesheet_path(@recording)
    assert_response :success
    assert_select "[data-testid=group-timesheets-tracking-off]"
    assert_select "[data-testid=group-timesheets-submit]", count: 0
    # Admin du hub : on lui montre où se trouve la bascule.
    assert_select "[data-testid=group-timesheets-tracking-settings]"

    assert_no_difference -> { lignes_du_projet.count } do
      post schedule_entry_group_timesheet_path(@recording), params: payload(people: { @invite.id => {} })
    end
    assert_response :unprocessable_content
  end

  test "une réunion à 23 h à Bruxelles se pointe le bon jour, pas le lendemain UTC" do
    debut = ActiveSupport::TimeZone["Europe/Brussels"].parse(4.days.ago.strftime("%Y-%m-%d 23:00"))
    rec = composer_reunion(starts_at: debut, ends_at: debut + 1.hour, titre: "Veillée")
    entry = rec.recordable
    entry.designate_organizers!([ @orga.id ])
    entry.designate_participants!([ @invite.id ])

    assert_equal debut.in_time_zone("Europe/Brussels").to_date, entry.group_timesheet_day

    connecter @orga
    post schedule_entry_group_timesheet_path(rec),
         params: { hours: "1", description: "Veillée", people: { @invite.id.to_s => { "selected" => "1" } } }
    assert_response :success

    ligne = lignes_du_projet.find_by(user_id: @invite.id)
    assert_equal debut.in_time_zone("Europe/Brussels").to_date, ligne.worked_on
  end

  # ── ISC-1237 (#1242) — le hors forfait, PAR PERSONNE ────────────────────────

  test "la modale offre une case « hors forfait » par personne, décochée" do
    connecter @orga
    get new_schedule_entry_group_timesheet_path(@recording)
    assert_response :success

    [ @orga, @invite, @tiers ].each do |personne|
      assert_select "[data-testid=group-timesheets-beyond-#{personne.id}]", 1
      assert_select "[data-testid=group-timesheets-beyond-#{personne.id}][checked]", 0
      # Chaque personne a SON contrôleur : la case de l'un ne suit pas le
      # segment de l'autre.
      assert_select "[data-controller~='timesheet-nature'] [data-testid=group-timesheets-beyond-#{personne.id}]", 1
    end
  end

  test "une personne hors forfait, une autre non, une troisième en Semos" do
    connecter @orga
    post schedule_entry_group_timesheet_path(@recording),
         params: payload(people: {
           @orga.id => { "billable" => "1" },
           @invite.id => { "billable" => "1", "beyond_package" => "1" },
           # Le segment Semos gagne sur la case : sans JS, elle pourrait arriver
           # cochée — le serveur ne la lit pas plutôt que de refuser TOUT le lot.
           @tiers.id => { "billable" => "0", "beyond_package" => "1" }
         })
    assert_response :success

    lignes = lignes_du_projet.index_by(&:user_id)
    assert_not lignes[@orga.id].beyond_package?
    assert lignes[@invite.id].beyond_package?
    assert lignes[@invite.id].billable?, "hors forfait RESTE facturable"
    assert_not lignes[@tiers.id].billable?
    assert_not lignes[@tiers.id].beyond_package?
  end

  test "un refus garde les cases cochées telles quelles" do
    connecter @orga
    post schedule_entry_group_timesheet_path(@recording),
         params: payload(hours: "0", people: { @invite.id => { "billable" => "1", "beyond_package" => "1" } })

    assert_response :unprocessable_content
    assert_select "[data-testid=group-timesheets-beyond-#{@invite.id}][checked]", 1
  end

  # ── ISC-1449 — on corrige depuis la page ────────────────────────────────────
  # Le scénario du premier CA : « 2 » tapé dans chaque km en croyant saisir des
  # heures. Un premier lot posé, puis la modale rouverte, prégarnie, et un
  # second envoi qui CORRIGE au lieu de dupliquer.

  def premier_pointage!
    connecter @orga
    post schedule_entry_group_timesheet_path(@recording), params: payload(people: {
      @orga.id => { "kilometers" => "2", "billable" => "1" },
      @invite.id => { "kilometers" => "2", "billable" => "1", "beyond_package" => "1" },
      @tiers.id => { "kilometers" => "2", "billable" => "0" }
    })
    assert_response :success
    assert_equal 3, lignes_du_projet.count
  end

  test "ISC-1449 — après un premier pointage, le bouton dit « Corriger » et la modale est prégarnie" do
    premier_pointage!

    get schedule_entry_path(@recording)
    assert_select "[data-testid=group-timesheets-open][data-mode=correction]", text: "Corriger les heures"

    get new_schedule_entry_group_timesheet_path(@recording)
    assert_response :success
    assert_select "[data-testid=group-timesheets-modal][data-mode=correction]"
    assert_select "#group-timesheets-title", text: "Corriger les heures de la réunion"
    assert_select "[data-testid=group-timesheets-correction-hint]"
    assert_select "[data-testid=group-timesheets-submit][value=?]", "Enregistrer les corrections"
    # Cochés = les trois pointés ; durée = celle des lignes (toutes égales) ;
    # km / nature / hors forfait par personne, tels qu'en base.
    [ @orga, @invite, @tiers ].each do |personne|
      assert_select "[data-testid=group-timesheets-check-#{personne.id}][checked]"
      assert_select "[data-testid=group-timesheets-km-#{personne.id}][value=?]", "2"
    end
    assert_select "[data-testid=group-timesheets-hours][value=?]", "2.5"
    assert_select "[data-testid=group-timesheets-note][value=?]", "Semisto Day — automne"
    assert_select "[data-testid=group-timesheets-billable-#{@invite.id}][checked]"
    assert_select "[data-testid=group-timesheets-beyond-#{@invite.id}][checked]"
    assert_select "[data-testid=group-timesheets-volunteer-#{@tiers.id}][checked]"
    assert_select "[data-testid=group-timesheets-beyond-#{@orga.id}][checked]", count: 0
  end

  test "ISC-1449 — deux durées différentes en base : le champ durée reste VIDE, rien n'est inventé" do
    premier_pointage!
    lignes_du_projet.find_by(user_id: @tiers.id).update!(hours: 1)

    get new_schedule_entry_group_timesheet_path(@recording)
    assert_select "[data-testid=group-timesheets-hours]:not([value])"
  end

  test "ISC-1449 — un second envoi avec les km corrigés MET À JOUR les lignes, jamais dupliquées" do
    premier_pointage!
    ids_avant = lignes_du_projet.order(:id).pluck(:id)

    assert_no_difference -> { lignes_du_projet.count } do
      post schedule_entry_group_timesheet_path(@recording), params: payload(hours: "3", people: {
        @orga.id => { "kilometers" => "0", "billable" => "1" },
        @invite.id => { "kilometers" => "18", "billable" => "1" },
        @tiers.id => { "kilometers" => "42", "billable" => "1", "beyond_package" => "1" }
      })
    end
    assert_response :success
    assert_equal ids_avant, lignes_du_projet.order(:id).pluck(:id), "les MÊMES lignes, corrigées"

    lignes = lignes_du_projet.index_by(&:user_id)
    assert_equal [ 3.0, 3.0, 3.0 ], lignes.values.map { |l| l.hours.to_f }
    assert_equal 0, lignes[@orga.id].kilometers
    assert_equal 18, lignes[@invite.id].kilometers
    assert_equal 42, lignes[@tiers.id].kilometers
    assert_not lignes[@invite.id].beyond_package?, "le hors forfait se retire aussi"
    assert lignes[@tiers.id].billable?, "Semos → Facturable, corrigé"
    assert lignes[@tiers.id].beyond_package?
    assert_equal "#{@tiers.display_name} — 3.0 h", lignes[@tiers.id].recording.title, "le titre suit les heures"
    lignes.each_value { |l| assert_equal @entry.id, l.schedule_entry_id, "rattachée à la réunion" }

    assert_match "3 lignes mises à jour.", response.body
  end

  test "ISC-1449 — une personne ajoutée a UNE ligne de plus, une décochée voit la sienne à la corbeille" do
    premier_pointage!
    surprise = User.create!(email_address: "cinq@example.com", full_name: "Cinq Aubépine", password: "password")
    Membership.find_or_create_by!(user: surprise, hub: @hub) { |m| m.role = "member" }
    @entry.designate_participants!([ @orga.id, @invite.id, @tiers.id, surprise.id ])
    ligne_tiers = lignes_du_projet.find_by(user_id: @tiers.id)

    assert_difference -> { lignes_du_projet.count }, 1 do
      post schedule_entry_group_timesheet_path(@recording), params: {
        hours: "2.5", description: "Semisto Day — automne",
        people: { @orga.id.to_s => { "selected" => "1", "kilometers" => "0" },
                  @invite.id.to_s => { "selected" => "1", "kilometers" => "18" },
                  @tiers.id.to_s => { "selected" => "0", "kilometers" => "2" },
                  surprise.id.to_s => { "selected" => "1", "kilometers" => "7" } }
      }
    end
    assert_response :success

    assert_equal "trashed", ligne_tiers.recording.reload.status, "décochée → sa ligne est à la corbeille, pas détruite"
    assert Timesheet.exists?(ligne_tiers.id)
    nouvelle = lignes_du_projet.find_by(user_id: surprise.id)
    assert_equal 7, nouvelle.kilometers
    assert_equal @entry.id, nouvelle.schedule_entry_id
    assert_match "2 lignes mises à jour, 1 ajoutée, 1 mise à la corbeille.", response.body

    # Et la modale rouverte ne propose plus la ligne jetée comme existante.
    get new_schedule_entry_group_timesheet_path(@recording)
    assert_select "[data-testid=group-timesheets-check-#{@tiers.id}][checked]", count: 0
    assert_select "[data-testid=group-timesheets-check-#{surprise.id}][checked]"
  end

  test "ISC-1449 — la note changée à la correction suit les lignes, et le repli ne les perd pas" do
    # Lignes d'AVANT la colonne : sans `schedule_entry_id`, retrouvées par le
    # titre. La correction les rattache ET change la note ; la modale suivante
    # les retrouve par l'id — plus besoin du titre.
    [ @orga, @invite ].each do |personne|
      Timesheet.compose_for!(project: @project, creator: @orga,
                             sheet: Timesheet.new(user: personne, worked_on: @entry.group_timesheet_day,
                                                  hours: 2.5, kilometers: 2, description: "Semisto Day — automne"))
    end
    assert lignes_du_projet.all? { |l| l.schedule_entry_id.nil? }

    connecter @orga
    assert_no_difference -> { lignes_du_projet.count } do
      post schedule_entry_group_timesheet_path(@recording),
           params: payload(description: "CA de rentrée", people: { @orga.id => { "kilometers" => "0" },
                                                                   @invite.id => { "kilometers" => "30" } })
    end
    assert_response :success
    assert_equal [ "CA de rentrée" ], lignes_du_projet.pluck(:description).uniq
    assert_equal [ @entry.id ], lignes_du_projet.pluck(:schedule_entry_id).uniq

    get new_schedule_entry_group_timesheet_path(@recording)
    assert_select "[data-testid=group-timesheets-modal][data-mode=correction]"
    assert_select "[data-testid=group-timesheets-note][value=?]", "CA de rentrée"
    assert_select "[data-testid=group-timesheets-km-#{@invite.id}][value=?]", "30"
  end

  test "ISC-1449 — une correction invalide ne touche à RIEN (transaction)" do
    premier_pointage!
    avant = lignes_du_projet.order(:id).map { |l| [ l.hours.to_f, l.kilometers ] }

    post schedule_entry_group_timesheet_path(@recording), params: payload(hours: "3", people: {
      @orga.id => { "kilometers" => "-5" }, @invite.id => { "kilometers" => "18" }, @tiers.id => {}
    })
    assert_response :unprocessable_content
    assert_equal avant, lignes_du_projet.order(:id).map { |l| [ l.hours.to_f, l.kilometers ] }
  end

  test "après l'envoi, chacun retrouve SA ligne dans « Mes heures »" do
    connecter @orga
    post schedule_entry_group_timesheet_path(@recording), params: payload(people: { @invite.id => {} })
    assert_response :success

    connecter @invite
    get my_timesheets_path
    assert_response :success
    assert_match "Semisto Day — automne", response.body
  end
end
