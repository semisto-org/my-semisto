require "application_system_test_case"

# T9 Réunions (ISC-821/D13, #997) — LE LIEN DE VISIO au navigateur.
#
# Deux gestes, et pas un de plus : un organisateur clique « Obtenir un lien
# Google Meet » sur la ligne Lieu et le lien s'y installe ; pendant la réunion,
# « Rejoindre la visio » est là, en évidence, dans le bandeau vert (l'emplacement
# que T3 avait réservé).
#
# Google est DOUBLÉ — aucun test de ce dépôt n'appelle la vraie API. Les
# identifiants, eux, sont posés comme en prod : les trois variables
# d'environnement du mode d'emploi, pour que ce banc prouve aussi que
# `Plans/GoogleMeet.md` nomme bien ce que le code va chercher.
#
# Sert aussi de banc de captures pour la PR (desktop + mobile).
class MeetingLinkTest < ApplicationSystemTestCase
  MEET = "https://meet.google.com/abc-defg-hij".freeze

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @user, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
    poser_les_identifiants!
    sign_in_as @user
  end

  teardown do
    @identifiants_avant&.each { |cle, valeur| valeur.nil? ? ENV.delete(cle) : ENV[cle] = valeur }
  end

  def editer!(titre, debut, fin = nil, lieu: "Les 4 Sources — grande salle")
    recording = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                                   recordable: ScheduleEntry.new(starts_at: debut, ends_at: fin, location: lieu),
                                   title: titre)
    entry = recording.recordable
    entry.designate_organizers!([ @user.id ])
    entry.designate_participants!([ @user.id ])
    entry
  end

  test "un organisateur obtient un lien Google Meet, et il s'installe sur la ligne Lieu" do
    reunion = editer!("Semisto Day — automne", 2.days.from_now.change(hour: 9))

    visit schedule_entry_path(reunion.recording)
    assert_selector "[data-testid=meeting-link-create]", text: "Obtenir un lien Google Meet"
    screenshot_fullpage("reunions-t9-obtenir-le-lien")

    stub_singleton(GoogleMeet, :creer_espace!, -> { MEET }) do
      js_submit "[data-testid=meeting-link-create]"
      # Le lien est là, sur la ligne Lieu, sous la forme que toute l'app connaît
      # déjà : la pastille « Rejoindre ».
      assert_selector "[data-testid=event-join]", wait: ATTENTE_SERVEUR
    end

    assert_equal MEET, reunion.reload.meeting_url
    assert_equal MEET, find("[data-testid=event-join]")[:href]
    # La salle n'a pas été effacée par le lien : les deux cohabitent.
    assert_selector "[data-testid=event-location]", text: "Les 4 Sources — grande salle"
    # Et le bouton s'efface : une réunion n'a qu'une porte.
    assert_no_selector "[data-testid=meeting-link-create]"
    screenshot_fullpage("reunions-t9-lien-pose")

    # 2026-10-21 — le bouton icône à côté de « Rejoindre » copie le lien, et la
    # coche dit « Copié » le temps d'un coup d'œil.
    find("[data-testid=event-copy-join-btn]").click
    assert_selector "[data-testid=event-copy-join][data-copied=true]"
    assert_selector "[data-testid=event-copy-join-btn][title='Copié ✓']"
    screenshot_fullpage("reunions-t9-lien-copie")
  end

  test "pendant la réunion, « Rejoindre la visio » est en évidence au bandeau" do
    reunion = editer!("Semisto Day — automne", 1.hour.ago, 3.hours.from_now,
                      lieu: "Les 4 Sources — grande salle · #{MEET}")
    reunion.start_meeting!(@user)

    visit schedule_entry_path(reunion.recording)
    assert_selector "[data-testid=meeting-banner]"
    assert_selector "[data-testid=meeting-banner] [data-testid=meeting-join-visio]",
                    text: "Rejoindre la visio"
    assert_equal MEET, find("[data-testid=meeting-join-visio]")[:href]
    screenshot_fullpage("reunions-t9-rejoindre-la-visio")
  end

  # 2026-10-28 (Michael) — « combien de personnes sont en ligne sur le Google
  # Meet ? » : la pastille se charge dans son cadre, à côté du bouton.
  test "pendant la réunion, « N en ligne » s'affiche à côté de « Rejoindre la visio »" do
    reunion = editer!("Semisto Day — automne", 1.hour.ago, 3.hours.from_now,
                      lieu: "Les 4 Sources — grande salle · #{MEET}")
    reunion.start_meeting!(@user)

    stub_singleton(GoogleMeet, :presents, ->(url) { url == MEET ? 4 : nil }) do
      visit schedule_entry_path(reunion.recording)
      assert_selector "[data-testid=meeting-banner] [data-testid=meet-presence-count]", text: "4 en ligne",
                      wait: ATTENTE_SERVEUR
      # Et sur la ligne Lieu, à côté de « Rejoindre » : deux cadres, deux identifiants.
      assert_selector "[data-testid=meet-presence-count]", count: 2, wait: ATTENTE_SERVEUR
      screenshot_fullpage("reunions-visio-en-ligne")
    end
  end

  private

  # Les trois variables que `GoogleMeet::Config` va chercher — des valeurs
  # jouets, jamais un vrai jeton : aucun secret, même mort, ne dort dans le
  # dépôt. Google est doublé de toute façon (`stub_singleton`), ces valeurs ne
  # servent qu'à faire répondre « je suis configuré » à la vue.
  IDENTIFIANTS = { "GOOGLE_MEET_CLIENT_ID" => "1234-abc.apps.googleusercontent.com",
                   "GOOGLE_MEET_CLIENT_SECRET" => "GOCSPX-secret-de-test",
                   "GOOGLE_MEET_REFRESH_TOKEN" => "1//04-jeton-de-test" }.freeze

  def poser_les_identifiants!
    @identifiants_avant = IDENTIFIANTS.keys.index_with { |cle| ENV[cle] }
    IDENTIFIANTS.each { |cle, valeur| ENV[cle] = valeur }
  end
end
