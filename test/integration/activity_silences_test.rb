require "test_helper"

# Le fil « Activité », comparé à leur « Latest Activity » le 2026-08-02.
#
# Leur fil écrit les SILENCES : « No activity for 4 days », « No activity for
# 28 days », entre deux groupes de jours. Il annonce aussi, en tête de chaque
# journée, combien de personnes ont bougé (« 1 person active »). Et il filtre
# par projet ET par personne — « Showing [All projects] by [Everyone] ».
#
# Le nôtre alignait les jours sans rien dire entre eux : deux en-têtes qui se
# suivent donnent l'illusion d'un fil continu, et il fallait lire puis soustraire
# deux dates pour distinguer « hier » de « il y a trois semaines ». Sur un hub où
# l'activité est irrégulière — le nôtre — c'est l'information principale.
class ActivitySilencesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
  end

  # Le silence se lit AU-DESSUS d'une journée et décrit le trou du côté RÉCENT —
  # comme chez eux, où « No activity for 4 days » est posé au-dessus du 29
  # juillet, quatre jours avant aujourd'hui. Calculé du côté ancien, le fil
  # annonçait « 10 jours » entre le 31 et le 30 juillet : deux jours consécutifs.
  test "le silence au-dessus d'une journée décrit le trou du côté récent" do
    evenement("Récent", @user, 1.day.ago)
    evenement("Ancien", @user, 12.days.ago)

    get activity_feed_path
    assert_response :success

    silences = css_select("[data-testid=activity-silence]").map { |n| n.text.strip }
    assert_equal [ I18n.t("ui.activity_silence", count: 1),   # depuis hier
                   I18n.t("ui.activity_silence", count: 10) ], # 12e → 1er jour
                 silences
  end

  test "deux journées consécutives n'inventent pas de silence entre elles" do
    evenement("Hier", @user, 1.day.ago)
    evenement("Avant-hier", @user, 2.days.ago)

    get activity_feed_path

    silences = css_select("[data-testid=activity-silence]").map { |n| n.text.strip }
    assert_equal [ I18n.t("ui.activity_silence", count: 1) ], silences,
      "seul le silence depuis hier doit s'écrire — entre hier et avant-hier, il n'y a rien à dire"
  end

  # Rien depuis aujourd'hui : aucune marque en tête. Un « aucune activité pendant
  # 0 jour » serait du bruit. L'heure est ancrée à midi : `2.hours.ago` passé
  # minuit tombe la veille, et le test dépendrait de l'heure à laquelle il tourne.
  test "une journée active aujourd'hui n'annonce aucun silence en tête" do
    evenement("Ce matin", @user, Time.current.middle_of_day)

    get activity_feed_path
    assert_select "[data-testid=activity-day]", 1
    assert_select "[data-testid=activity-silence]", 0
  end

  test "chaque journée annonce combien de personnes ont bougé" do
    evenement("A", @user, Time.current.middle_of_day)
    evenement("B", @other_one, Time.current.middle_of_day - 1.minute)
    evenement("C", @user, Time.current.middle_of_day - 2.minutes)

    get activity_feed_path
    assert_select "[data-testid=activity-actors]", 1 do |nodes|
      assert_equal I18n.t("ui.activity_actors", count: 2), nodes.first.text.strip,
        "trois événements, deux personnes — c'est le nombre de PERSONNES qui compte"
    end
  end

  test "le fil se filtre par personne, et le filtre reste dans le même formulaire que le projet" do
    evenement("Fait par moi", @user, Time.current.middle_of_day)
    evenement("Fait par elle", @other_one, Time.current.middle_of_day - 1.minute)

    get activity_feed_path(person_id: @other_one.id)
    assert_response :success

    assert_match "Fait par elle", response.body
    assert_no_match "Fait par moi", response.body

    # Les deux sélecteurs dans UN formulaire : séparés, changer l'un effacerait
    # l'autre à la soumission.
    # #1030 — ce sont désormais les deux SÉLECTEURS PARTAGÉS. On vise leur repli
    # sans JavaScript (`-select` pour le projet, `-fallback` pour la personne),
    # c'est-à-dire ce que le formulaire soumet vraiment.
    assert_select "form[data-testid=activity-filter]" do
      assert_select "[data-testid=activity-project-select]", 1
      assert_select "[data-testid=activity-person-fallback]", 1
    end
  end

  test "on ne peut pas filtrer sur quelqu'un d'un autre hub" do
    foreign = User.create!(full_name: "Pau Català", email_address: "pau@example.org", password: "motdepasse123")
    evenement("Visible", @user, Time.current.middle_of_day)

    get activity_feed_path(person_id: foreign.id)
    assert_response :success
    assert_match "Visible", response.body,
      "un identifiant hors hub doit être ignoré, pas produire un fil vide et muet"
  end

  # « Filter… » — le troisième filtre de leur ligne. Filtre de VUE : il porte sur
  # ce qu'on LIT dans une ligne, pas sur le corps des messages.
  test "le champ Filter réduit le fil au terme cherché" do
    evenement("Taille des pommiers", @user, Time.current.middle_of_day)
    evenement("Commande de paillage", @user, Time.current.middle_of_day - 1.minute)

    get activity_feed_path(q: "paillage")
    assert_response :success

    assert_match "Commande de paillage", response.body
    assert_no_match "Taille des pommiers", response.body
  end

  test "on peut filtrer sur le nom du projet ou celui de la personne" do
    evenement("Chose", @other_one, Time.current.middle_of_day)

    get activity_feed_path(q: "Cercle IT")
    assert_match "Chose", response.body, "le nom du PROJET fait partie de ce qu'on lit dans la ligne"

    get activity_feed_path(q: @other_one.display_name)
    assert_match "Chose", response.body, "le nom de l'ACTEUR aussi"
  end

  # Filtré APRÈS la limite de 100, le champ n'aurait cherché que dans les 100
  # dernières lignes et se serait tu sur le reste : la question porte sur le fil,
  # pas sur sa dernière page.
  test "le filtre cherche au-delà des 100 dernières lignes" do
    evenement("Aiguille dans la botte", @user, 200.days.ago)
    120.times { |i| evenement("Bruit #{i}", @user, Time.current.middle_of_day - i.minutes) }

    get activity_feed_path(q: "Aiguille")
    assert_match "Aiguille dans la botte", response.body,
      "l'événement cherché est bien au-delà des 100 plus récents"
  end

  # Les trois filtres se conservent l'un l'autre : changer de projet ne doit pas
  # effacer le terme, et filtrer ne doit pas effacer le projet.
  test "les trois filtres se conservent" do
    evenement("Chose", @user, Time.current.middle_of_day)

    get activity_feed_path(q: "Chose", project_id: @project.id)
    assert_select "form[data-testid=activity-filter] input[type=hidden][name=q][value=?]", "Chose", 1
    assert_select "input[type=hidden][name=project_id][value=?]", @project.id.to_s
  end

  # « Michael uploaded 2 files » montre chez eux les DEUX images, en petit
  # (`.inline_media_box`). Sur un fil de chantier, c'est la différence entre
  # « quelqu'un a mis une photo » et « voilà l'état de la parcelle ».
  test "un fichier image déposé montre sa vignette dans le fil" do
    upload = televersement("terrain.png", "image/png")

    get activity_feed_path
    assert_response :success

    assert_select "[data-testid=activity-thumb] img", 1
    # Sans dimensions déclarées, la boîte fait 0×0 avant chargement et Chrome ne
    # déclenche jamais un `loading="lazy"` : mesuré, `complete` restait faux.
    assert_select "[data-testid=activity-thumb] img[loading]", 0,
      "une vignette différée sans dimensions ne se charge jamais"

    # ET la variante se FABRIQUE vraiment. Sans cette ligne, le test se contente
    # de la balise : sur ma base de dev, l'`<img>` était bien là et l'image ne
    # chargeait pas (`naturalWidth: 0`) — la variante levait
    # `Vips::Error: pngload: IDAT stream error`. Une balise qui pointe vers rien
    # est un cadre vide, exactement ce qu'on voulait éviter.
    assert upload.recordable.file.variant(resize_to_limit: [ 128, 128 ]).processed.key.present?,
      "la vignette doit pouvoir être fabriquée, pas seulement référencée"
  end

  # Un plan AutoCAD est déclaré `image/vnd.dwg` : il passe le filtre « image/ »
  # mais ActiveStorage ne sait pas le transformer — la variante levait
  # `ActiveStorage::InvariableError` et le fil entier répondait 500
  # (TERRANOVA-2026-Q, vu en prod le 2026-08-18). Le fichier reste annoncé dans
  # la ligne ; seule la vignette s'abstient.
  test "une image que l'on ne sait pas transformer ne casse pas le fil" do
    televersement("plan-parcelle.dwg", "image/vnd.dwg")

    get activity_feed_path
    assert_response :success
    assert_select "[data-testid=activity-thumb]", 0
  end

  # Un cadre vide serait pire que rien : sans image, la vignette ne se rend pas.
  test "un fichier qui n'est pas une image ne laisse pas de cadre vide" do
    televersement("releve.txt", "text/plain")

    get activity_feed_path
    assert_select "[data-testid=activity-thumb]", 0
  end

  test "un message sans pièce jointe non plus" do
    evenement("Simple message", @user, Time.current.middle_of_day)

    get activity_feed_path
    assert_select "[data-testid=activity-thumb]", 0
  end

  # ── #1030 — UNE seule lecture : le RÉSUMÉ ─────────────────────────────────

  test "l'écran n'offre plus qu'une lecture, et ?vue=frise ne ressuscite rien" do
    evenement("Chose", @user, Time.current.middle_of_day)

    get activity_feed_path
    assert_select "[data-testid=activity-views]", 0, "la bascule Frise | Résumé est retirée"
    assert_select "[data-testid=activity-view-frise]", 0
    assert_select "[data-testid=activity-wrapup]", 1, "le résumé est la seule lecture"

    # Le paramètre n'est plus lu : une vieille URL en signet rend le résumé, pas
    # une frise ressuscitée par un paramètre orphelin.
    get activity_feed_path(vue: "frise")
    assert_response :success
    assert_select "[data-testid=activity-wrapup]", 1
    assert_select "[data-testid=activity-timeline]", 0
    assert_select "[data-testid=activity-entry]", 0
  end

  # Le résumé groupe par PROJET et liste les objets touchés — pas les événements.
  # Trois commentaires sur le même document font bouger un document, pas trois
  # choses.
  test "le résumé groupe par projet et ne compte chaque objet qu'une fois" do
    other_project = Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @user)
    other_project.project_memberships.create!(user: @user)
    other_board = other_project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording

    message = evenement("Point de chantier", @user, Time.current.middle_of_day)
    # Deux événements de PLUS sur le même objet.
    2.times { message.record_event!(actor: @user, action: "commented") }
    Event.where(target: message).update_all(created_at: Time.current.middle_of_day)

    elsewhere = Recording.compose!(bucket: other_project, creator: @user, parent: other_board,
                                  recordable: Message.new, title: "Semis de printemps")
    elsewhere.record_event!(actor: @user, action: "created")
    Event.where(target: elsewhere).update_all(created_at: Time.current.middle_of_day)

    get activity_feed_path(vue: "resume")
    assert_response :success

    assert_select "[data-testid=wrapup-project]", 2, "un bloc par projet"
    assert_select "[data-testid=wrapup-item]", 2,
      "trois événements sur le même objet ne font qu'UNE ligne"
  end

  # #1030 — les trois filtres se tiennent l'un l'autre : le terme texte voyage en
  # champ caché dans le formulaire des sélecteurs, les sélecteurs voyagent en
  # champs cachés dans celui du texte. Sans ça, changer de projet effacerait le
  # terme sous les doigts (et réciproquement).
  test "les trois filtres se conservent l'un l'autre" do
    evenement("Chose", @user, Time.current.middle_of_day)

    get activity_feed_path(q: "Chose", project_id: @project.id)
    assert_response :success

    assert_select "form[data-testid=activity-filter] input[type=hidden][name=q][value=Chose]", 1,
      "le terme cherché reste dans le formulaire des sélecteurs"
    assert_select "form input[type=hidden][name=project_id][value='#{@project.id}']", 1,
      "le projet filtré reste dans le formulaire du champ texte"
    # Et la croix d'effacement apparaît, puisqu'un filtre est posé.
    assert_select "[data-testid=activity-clear-filters]", 1
  end

  test "sans filtre posé, pas de croix d'effacement" do
    evenement("Chose", @user, Time.current.middle_of_day)

    get activity_feed_path
    assert_select "[data-testid=activity-clear-filters]", 0,
      "une croix permanente inviterait à effacer ce qui n'est pas là"
  end

  # Les silences et le compte de personnes restent affichés dans les deux
  # lectures : ce sont des propriétés de la JOURNÉE, pas de la frise.
  test "le résumé garde les silences et le compte de personnes" do
    evenement("Récent", @user, 1.day.ago)
    evenement("Ancien", @user, 12.days.ago)

    get activity_feed_path(vue: "resume")
    assert_select "[data-testid=activity-silence]", 2
    assert_select "[data-testid=activity-actors]", 2
  end

  private

  # `compose!` ne consigne rien au fil : c'est `record_event!` qui le fait. Le
  # test crée donc l'événement explicitement, comme le font les contrôleurs.
  def evenement(title, actor, at_time)
    recording = Recording.compose!(bucket: @project, creator: actor, parent: @board,
                                   recordable: Message.new, title: title)
    recording.record_event!(actor: actor, action: "created")
    Event.where(target: recording).update_all(created_at: at_time)
    recording
  end

  def televersement(name, type)
    vault = @project.tools.find_by(kind: "vault")&.root_recording ||
            @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    upload = Upload.new
    upload.file.attach(io: StringIO.new(image_content(type)), filename: name, content_type: type)
    recording = Recording.compose!(bucket: @project, creator: @user, parent: vault,
                                   recordable: upload, title: name)
    recording.record_event!(actor: @user, action: "created")
    Event.where(target: recording).update_all(created_at: Time.current.middle_of_day)
    recording
  end

  # Un PNG 1×1 valide : ActiveStorage refuse de faire une variante d'un fichier
  # qui n'est pas une image, et le test doit exercer le vrai chemin. Un DWG reçoit
  # ses vrais octets (en-tête AC1032) : des octets PNG feraient ré-identifier le
  # blob en image/png par Marcel, et le test raterait le cas de prod.
  def image_content(type)
    return "AC1032" + "\x00" * 32 if type == "image/vnd.dwg"
    return "pas une image" unless type.start_with?("image/")

    Base64.decode64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")
  end
end
