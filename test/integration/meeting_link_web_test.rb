require "test_helper"

# T9 Réunions (ISC-821/D13, #997) — LE LIEN DE VISIO à l'écran.
#
# Ce que ce banc prouve, et qui est le cœur de la tranche : les identifiants
# Google n'existent PAS ENCORE, et l'écran s'en accommode honnêtement — bouton
# désactivé avec une raison lisible, aucune exception, et la saisie manuelle
# d'un lien dans le champ Lieu qui continue de marcher exactement comme avant.
# Puis, une fois la clé posée, le bouton s'arme et le geste écrit le lieu.
class MeetingLinkWebTest < ActionDispatch::IntegrationTest
  MEET = "https://meet.google.com/abc-defg-hij".freeze

  setup do
    @orga = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga,
                               access: "all_access")
    [ @orga, @lecteur ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    @entry = editer!("Semisto Day — automne", 2.days.from_now)
  end

  def editer!(titre, debut, fin = nil, lieu: "Les 4 Sources — grande salle")
    recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
                                   recordable: ScheduleEntry.new(starts_at: debut, ends_at: fin, location: lieu),
                                   title: titre)
    entry = recording.recordable
    entry.designate_organizers!([ @orga.id ])
    entry.designate_participants!([ @orga.id, @lecteur.id ])
    entry
  end

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  # ── Le bouton, aux organisateurs seulement ──────────────────────────────────

  test "l'organisateur voit « Obtenir un lien Google Meet » sur la ligne Lieu" do
    avec_google_configure do
      connecter @orga
      get schedule_entry_path(@entry.recording)
      assert_response :success
      assert_select "[data-testid=meeting-link-create]", text: /Obtenir un lien Google Meet/
    end
  end

  test "un participant qui n'organise pas voit aussi le bouton (2026-11-03)" do
    avec_google_configure do
      connecter @lecteur
      get schedule_entry_path(@entry.recording)
      assert_response :success
      assert_select "[data-testid=meeting-link-create]", text: /Obtenir un lien Google Meet/
    end
  end

  # 2026-11-03 (séance 10446) — la personne qui a CRÉÉ l'événement garde le
  # bouton même quand elle a désigné d'autres organisateurs.
  test "le créateur qui n'organise pas voit quand même le bouton, et obtient le lien" do
    @entry.designate_organizers!([ @lecteur.id ])
    avec_google_configure do
      connecter @orga
      get schedule_entry_path(@entry.recording)
      assert_response :success
      assert_select "[data-testid=meeting-link-create]", text: /Obtenir un lien Google Meet/
    end
  end

  # ── Google pas encore branché : un état, pas une panne ──────────────────────

  test "sans configuration Google, le bouton est DÉSACTIVÉ avec une raison lisible" do
    sans_google do
      connecter @orga
      get schedule_entry_path(@entry.recording)
      assert_response :success
      assert_select "[data-testid=meeting-link-create]", 0
      assert_select "[data-testid=meeting-link-unavailable][disabled]", text: /pas encore branchée/
    end
  end

  # ── ISC-1451 — la visio s'éteint quand la réunion est terminée ──────────────

  test "ISC-1451 — « Rejoindre » se rend avant la fin, plus après ; la valeur reste en base" do
    hier = editer!("CA de rentrée", 1.day.ago.change(hour: 9), 1.day.ago.change(hour: 11),
                   lieu: "Salle du bas · #{MEET}")
    connecter @orga

    get schedule_entry_path(hier.recording)
    assert_response :success
    assert_select "[data-testid=event-join]", 1
    # 2026-10-21 — à côté de « Rejoindre », le bouton icône qui copie le lien.
    assert_select "[data-testid=event-copy-join] input[data-clipboard-target=source][value=?]", MEET
    assert_select "[data-testid=event-copy-join-btn][aria-label=?]", "Copier le lien"
    assert_select "[data-testid=event-location]", text: "Salle du bas"

    hier.start_meeting!(@orga)
    hier.end_meeting!(@orga)
    get schedule_entry_path(hier.recording)
    assert_response :success
    assert_select "[data-testid=event-join]", 0
    assert_select "[data-testid=event-copy-join]", 0
    # Le lieu, lui, reste lisible ; et le lien n'a pas bougé en base — il sert
    # encore à Google Agenda.
    assert_select "[data-testid=event-location]", text: "Salle du bas"
    assert_equal MEET, hier.reload.meeting_url
  end

  test "ISC-1451 — « Obtenir un lien Google Meet » ne s'offre plus sur une réunion terminée" do
    avec_google_configure do
      hier = editer!("CA de rentrée", 1.day.ago.change(hour: 9), 1.day.ago.change(hour: 11))
      connecter @orga
      get schedule_entry_path(hier.recording)
      assert_select "[data-testid=meeting-link-create]", 1

      hier.start_meeting!(@orga)
      hier.end_meeting!(@orga)
      get schedule_entry_path(hier.recording)
      assert_select "[data-testid=meeting-link-create]", 0
      assert_select "[data-testid=meeting-link-unavailable]", 0
    end
  end

  test "sans configuration Google, un POST forgé refuse proprement — aucune exception" do
    sans_google do
      connecter @orga
      assert_nothing_raised { post schedule_entry_meeting_link_path(@entry.recording) }
      assert_redirected_to schedule_entry_path(@entry.recording)
      assert_match(/pas encore branchée/, flash[:alert])
    end
    assert_nil @entry.reload.meeting_url
  end

  test "la saisie MANUELLE d'un lien dans le Lieu n'est jamais dégradée" do
    sans_google do
      connecter @orga
      patch schedule_entry_path(@entry.recording),
            params: { schedule_entry: { location: "Salle du bas · https://us02web.zoom.us/j/123456789" } }
      get schedule_entry_path(@entry.recording)
      assert_response :success
      # Le lien saisi à la main est bien LE lien de la visio, avec son bouton
      # « Rejoindre » — exactement comme avant cette tranche.
      assert_equal "https://us02web.zoom.us/j/123456789", @entry.reload.meeting_url
      assert_select "[data-testid=event-join]"
      # Et le bouton d'obtention s'efface : il y a déjà une porte.
      assert_select "[data-testid=meeting-link-unavailable]", 0
    end
  end

  # ── Le geste ────────────────────────────────────────────────────────────────

  test "l'organisateur clique, le lien atterrit dans le Lieu et « Rejoindre » apparaît" do
    avec_google_configure do
      avec_google do
        connecter @orga
        post schedule_entry_meeting_link_path(@entry.recording)
      end
      assert_redirected_to schedule_entry_path(@entry.recording)
      assert_equal MEET, @entry.reload.meeting_url

      follow_redirect!
      assert_select "[data-testid=event-join]"
      # Le bouton d'obtention a disparu : une réunion n'a qu'une porte.
      assert_select "[data-testid=meeting-link-create]", 0
    end
  end

  test "un non-organisateur qui clique obtient le lien (2026-11-03)" do
    avec_google_configure do
      avec_google do
        connecter @lecteur
        post schedule_entry_meeting_link_path(@entry.recording)
      end
      assert_redirected_to schedule_entry_path(@entry.recording)
      assert_nil flash[:alert]
      assert_equal MEET, @entry.reload.meeting_url
    end
  end

  test "un second clic refuse : le lien d'origine survit" do
    @entry.update!(location: "Salle du bas · https://meet.google.com/deja-la-xxx")
    avec_google_configure do
      avec_google do
        connecter @orga
        post schedule_entry_meeting_link_path(@entry.recording)
      end
      assert_match(/déjà un lien/, flash[:alert])
      assert_equal "https://meet.google.com/deja-la-xxx", @entry.reload.meeting_url
    end
  end

  test "Google refuse : le message est lisible, et le lieu ne bouge pas" do
    avec_google_configure do
      stub_singleton(GoogleMeet, :creer_espace!, -> { raise GoogleMeet::ApiError, "403 Domain-wide delegation not granted" }) do
        connecter @orga
        assert_nothing_raised { post schedule_entry_meeting_link_path(@entry.recording) }
      end
      assert_match(/delegation not granted/, flash[:alert])
      assert_nil @entry.reload.meeting_url
    end
  end

  # ── « Rejoindre la visio » au bandeau, pendant la réunion ───────────────────

  test "pendant la réunion, « Rejoindre la visio » est en évidence au bandeau" do
    @entry.update!(location: "Les 4 Sources · #{MEET}")
    @entry.start_meeting!(@orga)

    connecter @lecteur
    get schedule_entry_path(@entry.recording)
    assert_response :success
    assert_select "[data-testid=meeting-banner] [data-testid=meeting-join-visio]", text: /Rejoindre la visio/
    assert_select "[data-testid=meeting-join-visio][href=?]", MEET
    assert_select "[data-testid=meeting-banner] [data-testid=meeting-copy-visio] input[value=?]", MEET
  end

  test "sans lien de visio, l'emplacement du bandeau reste vide — aucune promesse creuse" do
    @entry.start_meeting!(@orga)
    connecter @orga
    get schedule_entry_path(@entry.recording)
    assert_select "[data-testid=meeting-visio-slot]"
    assert_select "[data-testid=meeting-join-visio]", 0
  end

  # ── 2026-10-28 (Michael) — « N en ligne » à côté de « Rejoindre la visio » ──

  test "réunion en cours avec un lien Meet : le bandeau porte la pastille, qui affiche « 3 en ligne »" do
    @entry.update!(location: MEET)
    @entry.start_meeting!(@orga)
    avec_google_configure do
      connecter @lecteur
      get schedule_entry_path(@entry.recording)
      assert_response :success
      cadre = css_select("[data-testid=meeting-banner] turbo-frame[data-testid=meet-presence]").first
      assert cadre, "la pastille vit à côté de « Rejoindre la visio »"
      assert_equal count_schedule_entry_meet_presence_path(@entry.recording, slot: "banner"), cadre["src"]

      stub_singleton(GoogleMeet, :presents, ->(url) { url == MEET ? 3 : nil }) do
        get cadre["src"]
      end
      assert_response :success
      assert_select "turbo-frame##{cadre['id']} [data-testid=meet-presence-count]", text: /3 en ligne/
    end
  end

  test "personne dans la visio, ou Google muet : le cadre reste vide" do
    @entry.update!(location: MEET)
    @entry.start_meeting!(@orga)
    avec_google_configure do
      connecter @orga
      [ 0, nil ].each do |valeur|
        stub_singleton(GoogleMeet, :presents, ->(_url) { valeur }) do
          get count_schedule_entry_meet_presence_path(@entry.recording, slot: "banner")
        end
        assert_response :success
        assert_select "[data-testid=meet-presence-count]", 0
      end
    end
  end

  test "hors créneau, ou sans visio Google branchée : aucune pastille, aucune lecture chez Google" do
    @entry.update!(location: MEET) # dans deux jours
    avec_google_configure do
      connecter @orga
      get schedule_entry_path(@entry.recording)
      assert_select "[data-testid=meet-presence]", 0

      appels = 0
      stub_singleton(GoogleMeet, :presents, ->(_url) { appels += 1 }) do
        get count_schedule_entry_meet_presence_path(@entry.recording)
      end
      assert_equal 0, appels
      assert_select "[data-testid=meet-presence-count]", 0
    end

    @entry.start_meeting!(@orga)
    sans_google do
      get schedule_entry_path(@entry.recording)
      assert_select "[data-testid=meet-presence]", 0
    end
  end

  private

  # Les identifiants POSÉS, exactement comme le mode d'emploi dit de les poser :
  # trois variables d'environnement, et rien d'autre — plus aucun fichier de clé
  # à monter, la voie compte de service est morte (cf. `Plans/GoogleMeet.md`).
  IDENTIFIANTS = { "GOOGLE_MEET_CLIENT_ID" => "1234-abc.apps.googleusercontent.com",
                   "GOOGLE_MEET_CLIENT_SECRET" => "GOCSPX-secret-de-test",
                   "GOOGLE_MEET_REFRESH_TOKEN" => "1//04-jeton-de-test" }.freeze

  def avec_google_configure(&block) = avec_env(IDENTIFIANTS, &block)

  def sans_google(&block) = avec_env(IDENTIFIANTS.keys.index_with { nil }, &block)

  def avec_env(valeurs)
    avant = valeurs.keys.index_with { |cle| ENV[cle] }
    valeurs.each { |cle, valeur| valeur.nil? ? ENV.delete(cle) : ENV[cle] = valeur }
    yield
  ensure
    avant.each { |cle, valeur| valeur.nil? ? ENV.delete(cle) : ENV[cle] = valeur }
  end

  def avec_google(url = MEET, &block)
    stub_singleton(GoogleMeet, :creer_espace!, -> { url }, &block)
  end
end
