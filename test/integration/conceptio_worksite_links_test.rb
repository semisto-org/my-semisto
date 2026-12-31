require "test_helper"

# ISC-931 (#1051, phase 2) — UNE PHOTO SE RATTACHE À CE QU'ELLE MONTRE.
#
# Le défaut : l'album de chantier sait où une photo a été prise, jamais CE
# QU'ELLE MONTRE. On voit un tronc et une bâche, sans savoir lequel des quarante
# plants du plan on regarde — et depuis le pommier, on ne retrouve aucune de ses
# photos.
#
# Ce banc tient la probe de l'ISC, dans son ordre :
#   · le rattachement se POSE depuis la visionneuse, et se RETIRE ;
#   · il se lit des DEUX BORDS — la photo nomme son sujet, la fiche du sujet
#     montre ses photos ;
#   · un élément CORBEILLÉ se rend sans laisser de lien mort.
#
# Et les trois invariants que le projet ne négocie pas :
#   · le rattachement est un RECORDABLE — commentaires, activité et corbeille
#     lui arrivent par héritage, pas par du code écrit ici ;
#   · les deux bords vivent dans le MÊME PROJET ;
#   · rien, jamais, ne part vers Immich.
class ConceptioWorksiteLinksTest < ActionDispatch::IntegrationTest
  # Le client de sonde : aucun banc n'a d'instance Immich. Il HÉRITE du vrai —
  # ce sont les méthodes du produit qu'on éprouve, pas un double. Et il NOTE ce
  # qu'on lui demande : c'est ce journal qui rend « aucune écriture vers Immich »
  # vérifiable au lieu d'affirmable.
  class ProbeClient < ImmichClient
    attr_reader :appels

    def initialize(medias: [])
      super(url: "https://photos.test", api_key: "cle-de-sonde")
      @medias = medias
      @appels = []
    end

    def configured? = true
    def albums = note(:albums) { [ { id: "album-123", name: "Chantier 2026", count: @medias.size } ] }
    def album(id) = note(:album) { albums.find { |a| a[:id] == id } }
    def album_media(_album_id) = note(:album_media) { [ @medias, false ] }
    def thumbnail(_asset_id) = note(:thumbnail) { { body: "octets", content_type: "image/jpeg" } }

    private

    def note(name) = (@appels << name) && yield
  end

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Chantier photo", kind: "design",
                              creator: @user, access: "all_access")
    @concept = @design.install_tool!(kind: "plan", creator: @user).root_recording
    @scene = @concept.recordable
    @scene.update!(width_m: 40, height_m: 25)
    @scene.link_album!(id: "album-123", name: "Chantier 2026")

    @apple_tree = place_plant("Malus domestica 'Reinette'")
    @pond = set_element("water", "Mare du bas")

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # ── Le décor ──────────────────────────────────────────────────────────────

  def place_plant(species, projet: @design, parent: nil)
    Recording.compose!(bucket: projet, creator: @user, parent: parent || concept_of(projet),
                       recordable: PlantMarker.new(x: 0.4, y: 0.6, species_name: species),
                       title: species)
  end

  def set_element(kind, name, projet: @design)
    points = kind == "water" ? [ [ 0.1, 0.1 ], [ 0.2, 0.1 ], [ 0.2, 0.2 ] ] : [ [ 0.3, 0.3 ] ]
    feature = CanvasFeature.new(kind: kind, name: name, geometry: { "points" => points })
    Recording.compose!(bucket: projet, creator: @user, parent: concept_of(projet),
                       recordable: feature, title: feature.display_label)
  end

  def concept_of(project) = project.tools.find_by(kind: "plan").root_recording

  def media(id, lat: nil, lng: nil, caption: nil)
    ImmichClient::Media.new(id: id, kind: "IMAGE", duration: nil, caption: caption,
                            taken_at: Time.zone.parse("2026-05-01 10:00"),
                            latitude: lat, longitude: lng)
  end

  def geolocated(id) = media(id, lat: 50.3281, lng: 4.8801)

  def with_immich(medias:)
    client = ProbeClient.new(medias: medias)
    stub_singleton(ImmichClient, :new, ->(*_a, **_kw) { client }) { yield client }
  end

  def see(medias: [ geolocated("photo-1") ], projet: @design)
    with_immich(medias: medias) { get project_worksite_photos_path(projet) }
    assert_response :success
  end

  # Le geste livré, tel que la visionneuse le pose.
  def rattacher(asset_id, topic, projet: @design, **options)
    post project_worksite_photo_links_path(projet),
         params: { asset_id: asset_id, subject_recording_id: topic.id }, **options
  end

  def link_of(topic)
    Recording.where(recordable_type: "WorksitePhotoLink")
             .find { |r| r.recordable.subject_recording_id == topic.id }
  end

  # ══ 1. Le rattachement se pose, et c'est un objet de la SPINE ══════════════

  test "rattacher une photo à un plant compose un Recording, enfant de la scène" do
    assert_difference -> { Recording.where(recordable_type: "WorksitePhotoLink").count }, 1 do
      rattacher("photo-1", @apple_tree)
    end
    assert_response :see_other

    recording = link_of(@apple_tree)
    assert_equal @design.id, recording.bucket_id, "le lien vit dans le projet du chantier"
    assert_equal @concept.id, recording.parent_id, "il se range sous la scène, comme le plant qu'il désigne"
    assert_equal "active", recording.status
    assert_equal @user, recording.creator
    assert_equal "photo-1", recording.recordable.asset_id
    assert_equal "Malus domestica 'Reinette'", recording.recordable.subject_label
  end

  # Le TITRE est ce que liront la recherche, l'activité et la corbeille. Sans
  # lui, un rattachement y apparaîtrait comme une ligne muette.
  test "le lien se nomme en français dans la spine" do
    rattacher("photo-1", @pond)

    assert_equal "Photo de « Mare du bas »", link_of(@pond).title
  end

  # LE CŒUR DE LA PHASE. Si l'un de ces trois échouait, il faudrait le
  # réimplémenter à la main — et ce serait l'architecture parallèle que l'ISA
  # interdit. Aucune ligne de `WorksitePhotoLink` ne les écrit : ils viennent du
  # `Recording`.
  test "le rattachement HÉRITE des commentaires, de l'activité et de la corbeille" do
    rattacher("photo-1", @apple_tree)
    recording = link_of(@apple_tree)

    # Commentaires — sans une ligne de code dédiée.
    comment = recording.comment!(creator: @user, body: "<div>Collet enterré, à reprendre</div>")
    assert_equal recording.id, comment.parent_id
    assert_equal 1, recording.children.active.where(recordable_type: "Comment").count

    # Activité — l'événement est posé par le geste, sur la spine partagée.
    assert Event.exists?(target: recording, action: "created"),
      "le fil d'activité doit voir le rattachement, comme tout autre recordable"

    # Corbeille — `trash!` de la spine, pas une colonne « retiré » à nous.
    recording.trash!
    assert_equal "trashed", recording.reload.status
    recording.restore!
    assert_equal "active", recording.reload.status
  end

  # ══ 2. La lecture, des DEUX bords ══════════════════════════════════════════

  test "bord PHOTO — la visionneuse nomme ce que la photo montre" do
    rattacher("photo-1", @apple_tree)
    see

    assert_select "[data-testid=viewer-links-photo-1]" do
      assert_select "li", text: /Malus domestica 'Reinette'/
    end
    assert_select "[data-testid=viewer-links-empty-photo-1]", 0,
      "une photo rattachée ne doit plus afficher l'état vide"
  end

  test "bord PHOTO — une photo sans rattachement le DIT au lieu de laisser un blanc" do
    see

    assert_select "[data-testid=viewer-links-empty-photo-1]",
      text: I18n.t("conceptio.worksite.links.empty")
  end

  test "bord SUJET — la fiche du plant montre ses photos" do
    rattacher("photo-1", @apple_tree)

    with_immich(medias: [ geolocated("photo-1") ]) do
      get conception_plant_marker_path(@apple_tree)
    end
    assert_response :success

    assert_select "[data-testid=subject-photos]"
    assert_select "[data-testid=subject-photos-count]",
      text: I18n.t("conceptio.worksite.links.subject_count", count: 1)
    assert_select "[data-testid=subject-photo-#{link_of(@apple_tree).id}]", 1
  end

  test "bord SUJET — la fiche d'un élément de calque montre AUSSI ses photos" do
    rattacher("photo-1", @pond)

    with_immich(medias: [ geolocated("photo-1") ]) { get conception_canvas_feature_path(@pond) }
    assert_response :success

    assert_select "[data-testid=subject-photo-#{link_of(@pond).id}]", 1
  end

  # Défaut latent trouvé en ouvrant ce panneau depuis le bord « sujet » : le
  # repli de `duplicate_numbers` rendait un TABLEAU vide là où la vue fait
  # `duplicates.positive?`, si bien qu'un plant SANS NUMÉRO faisait un 500. Tous
  # les plants de ce banc en sont dépourvus — cette assertion-ci le dit tout haut
  # pour que la correction ne reparte pas au premier refactor.
  test "le panneau d'un plant SANS NUMÉRO se rend au lieu de tomber en 500" do
    assert_nil @apple_tree.recordable.number

    with_immich(medias: []) { get conception_plant_marker_path(@apple_tree) }

    assert_response :success
    assert_select "[data-testid=marker-panel]"
  end

  test "bord SUJET — sans rattachement, la fiche le dit plutôt que de se taire" do
    with_immich(medias: []) { get conception_plant_marker_path(@apple_tree) }
    assert_response :success

    assert_select "[data-testid=subject-photos-empty]",
      text: I18n.t("conceptio.worksite.links.subject_empty")
  end

  # ══ 3. Le retrait ══════════════════════════════════════════════════════════

  test "détacher met le lien à la CORBEILLE et le retire des deux bords" do
    rattacher("photo-1", @apple_tree)
    recording = link_of(@apple_tree)

    assert_no_difference -> { Recording.where(recordable_type: "WorksitePhotoLink").count } do
      delete project_worksite_photo_link_path(@design, recording)
    end
    assert_response :see_other
    assert_equal "trashed", recording.reload.status,
      "détacher est une mise à la corbeille — un geste posé par erreur doit pouvoir se reprendre"

    see
    assert_select "[data-testid=viewer-link-#{recording.id}]", 0
    assert_select "[data-testid=viewer-links-empty-photo-1]", 1

    with_immich(medias: [ geolocated("photo-1") ]) { get conception_plant_marker_path(@apple_tree) }
    assert_select "[data-testid=subject-photo-#{recording.id}]", 0
  end

  # Le lien retiré rouvre le droit de le reposer : sans ça, une erreur de
  # rattachement serait définitive.
  test "une photo détachée peut être rattachée de nouveau au même plant" do
    rattacher("photo-1", @apple_tree)
    delete project_worksite_photo_link_path(@design, link_of(@apple_tree))

    assert_difference -> { Recording.active.where(recordable_type: "WorksitePhotoLink").count }, 1 do
      rattacher("photo-1", @apple_tree)
    end
  end

  # ══ 4. Pas de lien mort ════════════════════════════════════════════════════

  test "un élément CORBEILLÉ se rend sans lien mort, des deux bords" do
    rattacher("photo-1", @apple_tree)
    recording = link_of(@apple_tree)
    @apple_tree.trash!

    see
    assert_response :success, "la page doit se rendre, pas tomber sur un sujet disparu"
    assert_select "[data-testid=viewer-link-#{recording.id}]", 0,
      "un plant à la corbeille ne doit plus être nommé par la photo"
    assert_select "[data-testid=viewer-links-empty-photo-1]", 1

    # Et il n'est plus PROPOSÉ : offrir de rattacher à ce qui est à la corbeille
    # serait fabriquer le lien mort d'après.
    assert_select "[data-testid=viewer-link-subject] option[value=?]", @apple_tree.id.to_s, 0
  end

  # Le lien n'est pas DÉTRUIT pour autant : restaurer le plant le ramène. C'est
  # la différence entre « masqué parce que son sujet dort » et « perdu ».
  test "restaurer l'élément ramène le rattachement" do
    rattacher("photo-1", @apple_tree)
    recording = link_of(@apple_tree)
    @apple_tree.trash!
    @apple_tree.restore!

    see
    assert_select "[data-testid=viewer-link-#{recording.id}]", 1
  end

  # ══ 5. Les invariants de la spine ══════════════════════════════════════════

  test "un plant d'un AUTRE projet est refusé — les projets sont la colonne vertébrale" do
    other = Project.create!(hub: @hub, name: "Chantier voisin", kind: "design",
                            creator: @user, access: "all_access")
    other.install_tool!(kind: "plan", creator: @user)
    foreign = place_plant("Noyer du voisin", projet: other)

    assert_no_difference -> { Recording.where(recordable_type: "WorksitePhotoLink").count } do
      rattacher("photo-1", foreign)
    end
    assert_response :see_other
    assert_equal I18n.t("errors.worksite_photo_link.subject_other_project"), flash[:alert]
  end

  test "un sujet qui n'est ni plant ni élément de calque est refusé" do
    todoset = @design.install_tool!(kind: "todoset", name: "Tâches", creator: @user).root_recording
    list = Recording.compose!(bucket: @design, creator: @user, parent: todoset,
                               recordable: Todolist.new, title: "Plantation")

    assert_no_difference -> { Recording.where(recordable_type: "WorksitePhotoLink").count } do
      rattacher("photo-1", list)
    end
    assert_equal I18n.t("errors.worksite_photo_link.subject_not_attachable"), flash[:alert]
  end

  test "la même photo ne se rattache pas deux fois au même plant" do
    rattacher("photo-1", @apple_tree)

    assert_no_difference -> { Recording.active.where(recordable_type: "WorksitePhotoLink").count } do
      rattacher("photo-1", @apple_tree)
    end
    assert_equal I18n.t("errors.worksite_photo_link.already_linked"), flash[:alert]
  end

  # La garde vit sur la SPINE, donc l'API polymorphe se fait refuser pareil —
  # c'est la seule preuve qui compte : un contrôleur qui garderait seul serait
  # contourné par le jeton.
  test "la spine refuse un sujet étranger même sans passer par l'écran" do
    other = Project.create!(hub: @hub, name: "Chantier voisin", kind: "design",
                            creator: @user, access: "all_access")
    other.install_tool!(kind: "plan", creator: @user)
    foreign = place_plant("Noyer du voisin", projet: other)

    error = assert_raises(ActiveRecord::RecordInvalid) do
      Recording.compose!(bucket: @design, creator: @user, parent: @concept,
                         recordable: WorksitePhotoLink.new(asset_id: "photo-1", subject_recording: foreign),
                         title: "Photo")
    end
    assert_match(/autre projet/, error.message)
  end

  # ══ 6. La porte : lire n'est pas écrire ════════════════════════════════════

  test "un coordinateur non membre LIT l'album mais ne peut pas rattacher" do
    @design.update!(access: "invite_only")
    reader = users(:two)
    Membership.find_or_create_by!(user: reader, hub: @hub).update_column(:role, "member")
    InterfaceGrant.find_or_create_by!(user: reader, hub: @hub, interface: "conceptio")

    sign_in_as reader
    post switch_hub_path(@hub)

    # LECTURE — 200. Le chantier est listé dans Design Labs ; il ne peut pas
    # disparaître quand on l'ouvre.
    see
    # Et l'écran ne PROPOSE pas le geste qu'il refuserait.
    assert_select "[data-testid=viewer-link-form]", 0

    # ÉCRITURE — refusée. En JSON, c'est un 403 net.
    assert_no_difference -> { Recording.where(recordable_type: "WorksitePhotoLink").count } do
      rattacher("photo-1", @apple_tree, as: :json)
    end
    assert_response :forbidden

    # En HTML, le refus canonique du rôle Lecteur : 303 + message.
    rattacher("photo-1", @apple_tree)
    assert_response :see_other
    assert flash[:alert].present?, "un refus muet ferait chercher un bug là où il y a une règle"
  end

  test "un projet d'un AUTRE hub n'existe pas — 404, jamais 403" do
    other_hub = hubs(:catalunya)
    intruder = users(:two)
    Membership.find_or_create_by!(user: intruder, hub: other_hub).update!(role: "admin")
    sign_in_as intruder
    post switch_hub_path(other_hub)

    with_immich(medias: []) { get project_worksite_photos_path(@design) }
    assert_response :not_found

    rattacher("photo-1", @apple_tree)
    assert_response :not_found
  end

  # ══ 7. Aucune écriture vers Immich ═════════════════════════════════════════

  # L'invariante de l'epic, mesurée et non affirmée : on joue le cycle complet
  # (poser, lire des deux bords, retirer) et on relit le JOURNAL du client. Seules
  # des lectures y figurent. Le `rg` de la PR dit la même chose sur le code ; ce
  # test le dit sur l'exécution.
  test "poser et retirer un rattachement ne parle JAMAIS à Immich en écriture" do
    with_immich(medias: [ geolocated("photo-1") ]) do |client|
      get project_worksite_photos_path(@design)
      rattacher("photo-1", @apple_tree)
      get project_worksite_photos_path(@design)
      delete project_worksite_photo_link_path(@design, link_of(@apple_tree))

      assert client.appels.all? { |call| %i[albums album album_media thumbnail].include?(call) },
        "seules des lectures sont permises ; vu : #{client.appels.uniq.inspect}"
    end
    # L'album de la scène n'a pas bougé : ni son identifiant, ni son nom.
    assert_equal "album-123", @scene.reload.album_id
    assert_equal "Chantier 2026", @scene.album_name
  end

  # ══ 8. L'API polymorphe : complète PAR CONSTRUCTION ════════════════════════

  test "le rattachement entre dans l'API de la spine sans endpoint à lui" do
    assert Api::V1::RecordingsController::BUILDERS.key?("WorksitePhotoLink"),
      "un recordable sans builder est un trou dans la surface API"

    rattacher("photo-1", @apple_tree)
    recording = link_of(@apple_tree)

    get api_v1_recording_path(recording), headers: api_headers
    assert_response :success
    charge = JSON.parse(response.body).fetch("recording").fetch("worksite_photo_link")
    assert_equal "photo-1", charge["asset_id"]
    assert_equal "PlantMarker", charge["subject_type"]
    assert_equal "Malus domestica 'Reinette'", charge["subject_label"]
    assert charge["subject_active"]
  end

  def api_headers
    token = ApiToken.create!(user: @user, hub: @hub, name: "sonde-931")
    { "Authorization" => "Bearer #{token.raw_token}" }
  end
end
