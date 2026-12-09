require "test_helper"

# ISC-1158→1162/1164 (#1184) — LE SUIVI, PAR L'ÉCRAN.
#
# Le fil rouge : un BÂTISSEUR fait avancer, un membre ordinaire LIT. Ce que ce
# banc mesure vraiment, c'est la frontière entre les deux — et qu'aucun
# paramètre d'URL ne la franchit. Les trois vues de lecture (feuille de route,
# Nouveautés, tableau de bord) y sont aussi, chacune avec ce qui la distingue :
# la première est ouverte, la dernière ne l'est pas.
class BuilderWorkflowWebTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @projet = Project.builder
    @auteur = users(:one)
    @membre = users(:two) # membre simple, sans grant
    @batisseur = User.create!(email_address: "batisseur-suivi@example.com", password: "password",
                              first_name: "Bea", last_name: "Bâtisseuse")
    Membership.create!(user: @batisseur, hub: @hub, role: "member")
    InterfaceGrant.create!(user: @batisseur, interface: "builder", hub: nil)
  end

  # ── ISC-1158 — les pouvoirs à l'écran ──────────────────────────────────────

  test "un bâtisseur voit le menu « Statut », limité aux transitions permises" do
    demande = composer!(creator: @auteur)
    connecter(@batisseur)

    get builder_request_path(demande)
    assert_response :success
    assert_select "[data-testid=builder-status-menu]", 1
    # Depuis « Nouveau » : trois sorties, pas sept.
    assert_select "[data-testid=builder-status-to-considering]", 1
    assert_select "[data-testid=builder-status-to-planned]", 1
    assert_select "[data-testid=builder-status-to-declined]", 1
    assert_select "[data-testid=builder-status-to-in_progress]", 0,
      "le menu ne propose jamais ce que `transition!` refuserait ensuite"
    assert_select "[data-testid=builder-status-to-delivered]", 0
  end

  test "un non-bâtisseur ne voit QUE la pastille — rien dans le DOM ne dit le contraire" do
    demande = composer!(creator: @auteur)
    connecter(@membre)

    get builder_request_path(demande)
    assert_response :success
    assert_select "[data-testid=builder-status]", minimum: 1
    assert_select "[data-testid=builder-status-menu]", 0,
      "griser le menu révélerait un pouvoir qu'on n'a pas : il n'est pas rendu du tout"
  end

  test "la modale s'ouvre sur la transition demandée, avec son champ" do
    demande = composer!(creator: @auteur)
    connecter(@batisseur)

    get new_builder_request_status_path(demande, to: "planned")
    assert_response :success
    assert_select "[data-testid=builder-status-modal][data-to=planned]", 1
    assert_select "[data-testid=builder-status-note]", 1
    assert_select "[data-testid=builder-status-reason]", 0

    # Le REFUS, lui, demande une raison — et affiche son compteur.
    get new_builder_request_status_path(demande, to: "declined")
    assert_select "[data-testid=builder-status-reason]", 1
    assert_select "[data-testid=builder-status-counter]", 1
  end

  test "une transition avec un mot : flash, statut, frise et commentaire" do
    demande = composer!(creator: @auteur)
    connecter(@batisseur)

    post builder_request_status_path(demande),
         params: { to: "planned", note: "On s'en occupe dans les prochaines semaines." }
    assert_redirected_to builder_request_path(demande)
    follow_redirect!
    assert_includes response.body, "est passé à Planifié."
    assert_equal "planned", demande.recordable.reload.status
    assert_select "[data-testid=builder-timeline-step][data-step=planned]", 1
    assert_select "[data-testid=builder-timeline-note]", text: /prochaines semaines/
    assert_includes response.body, "prochaines semaines"
  end

  test "une transition interdite : flash FR qui NOMME le statut de départ" do
    demande = composer!(creator: @auteur)
    connecter(@batisseur)

    post builder_request_status_path(demande), params: { to: "delivered" }
    assert_redirected_to builder_request_path(demande)
    follow_redirect!
    assert_includes response.body, "est pas possible depuis Nouveau."
    assert_equal "new", demande.recordable.reload.status
  end

  test "un refus sans raison est refusé, et la demande ne bouge pas" do
    demande = composer!(creator: @auteur)
    connecter(@batisseur)

    post builder_request_status_path(demande), params: { to: "declined", reason: "non" }
    follow_redirect!
    assert_includes response.body, "au moins 20 caractères"
    assert_equal "new", demande.recordable.reload.status
  end

  test "un non-bâtisseur ne franchit rien : 403 en Turbo Stream, et rien ne bouge en HTML" do
    demande = composer!(creator: @membre)
    connecter(@membre)

    post builder_request_status_path(demande), params: { to: "planned" }, as: :turbo_stream
    assert_response :forbidden

    post builder_request_status_path(demande), params: { to: "planned" }
    assert_redirected_to builder_root_path
    assert_equal "new", demande.recordable.reload.status,
      "même sur SA PROPRE demande, l'auteur ne change pas de statut"
  end

  # ── ISC-1162 — un refus se lit ─────────────────────────────────────────────

  test "une demande refusée porte sa raison, perd son bouton de vote, et reste commentable" do
    demande = composer!(creator: @auteur)
    demande.recordable.transition!(to: "declined", by: @batisseur,
                                   reason: "Le calendrier vient d'une source externe qu'on ne maîtrise pas.")
    connecter(@membre)

    get builder_request_path(demande)
    assert_response :success
    assert_select "[data-testid=builder-declined-reason]", 1
    assert_includes response.body, "source externe"
    assert_select "[data-testid=builder-declined-by]", text: /Bea/
    assert_select "[data-testid=builder-vote]", 0, "on ne vote plus une demande tranchée"
    assert_select "form[action=?]", builder_request_comments_path(demande), minimum: 1,
      message: "on peut toujours argumenter — c'est ce qui permet de reconsidérer"

    # Et le filtre « Refusées » les montre (B3).
    get builder_requests_path(status: "declined")
    assert_select "[data-testid=builder-row][data-id='#{demande.id}']", 1
  end

  test "un bâtisseur reconsidère un refus : declined → considering" do
    demande = composer!(creator: @auteur)
    demande.recordable.transition!(to: "declined", by: @batisseur,
                                   reason: "On ne sait pas faire ça avec la source actuelle.")
    connecter(@batisseur)

    get builder_request_path(demande)
    assert_select "[data-testid=builder-status-to-considering]", 1

    post builder_request_status_path(demande), params: { to: "considering" }
    assert_equal "considering", demande.recordable.reload.status
    assert_nil demande.recordable.declined_reason
  end

  # ── ISC-1161 — « Résolu pour toi ? » ───────────────────────────────────────

  test "le panneau n'apparaît QUE pour l'auteur, et seulement sur une demande livrée" do
    demande = livrer!(creator: @auteur)

    connecter(@membre)
    get builder_request_path(demande)
    assert_select "[data-testid=builder-resolution]", 0

    connecter(@batisseur)
    get builder_request_path(demande)
    assert_select "[data-testid=builder-resolution]", 0, "celui qui livre ne coche pas « réglé » à la place de l'auteur"

    connecter(@auteur)
    get builder_request_path(demande)
    assert_select "[data-testid=builder-resolution]", 1
    assert_select "[data-testid=builder-resolution-yes]", 1
    assert_select "[data-testid=builder-resolution-no]", 1
  end

  test "« Oui, c'est réglé » enregistre la réponse et remplace le panneau" do
    demande = livrer!(creator: @auteur)
    connecter(@auteur)

    post builder_request_resolution_path(demande), params: { resolved: "1" }
    follow_redirect!
    assert_includes response.body, "est noté comme réglé"
    assert_equal "confirmed", demande.recordable.reload.author_resolution
    assert_select "[data-testid=builder-resolution-answered]", 1
    assert_select "[data-testid=builder-resolution-yes]", 0
  end

  test "« Non, pas pour moi » rouvre À l'étude et pose le mot dans le fil" do
    demande = livrer!(creator: @auteur)
    connecter(@auteur)

    post builder_request_resolution_path(demande),
         params: { resolved: "0", comment: "Ça marche sur desktop, pas sur mobile." }
    follow_redirect!
    assert_includes response.body, "on rouvre le chantier"
    assert_equal "considering", demande.recordable.reload.status
    assert_includes response.body, "pas sur mobile"
    assert_select "[data-testid=builder-timeline-step]", minimum: 3
  end

  test "un POST de résolution forgé par quelqu'un d'autre est refusé" do
    demande = livrer!(creator: @auteur)
    connecter(@membre)

    post builder_request_resolution_path(demande), params: { resolved: "1" }
    follow_redirect!
    assert_includes response.body, "Seule la personne qui a déposé la demande"
    assert_nil demande.recordable.reload.author_resolution
  end

  # ── ISC-1159 — la feuille de route ─────────────────────────────────────────

  test "la feuille de route range en trois colonnes, triées par voix, ouverte à tous" do
    planifiee = composer!(creator: @auteur, titre: "Exporter les heures")
    planifiee.recordable.transition!(to: "planned", by: @batisseur)
    petite = composer!(creator: @auteur, titre: "Renommer un onglet")
    petite.recordable.transition!(to: "planned", by: @batisseur)
    planifiee.recordable.vote!(@membre)

    en_cours = composer!(creator: @auteur, titre: "Le calendrier saute")
    en_cours.recordable.transition!(to: "planned", by: @batisseur)
    en_cours.recordable.transition!(to: "in_progress", by: @batisseur)

    livree = livrer!(creator: @auteur, titre: "La recherche ignore les accents")
    # Hors fenêtre de 60 jours : elle ne doit PAS s'y montrer.
    vieille = livrer!(creator: @auteur, titre: "Un très vieux correctif")
    vieille.recordable.update_columns(delivered_at: 90.days.ago)

    connecter(@membre) # sans grant : la lecture est ouverte
    get builder_roadmap_path
    assert_response :success
    assert_select "[data-testid=builder-roadmap-column]", 3
    assert_select "[data-testid=builder-roadmap-column][data-status=planned] [data-testid=builder-roadmap-card]", 2
    assert_select "[data-testid=builder-roadmap-column][data-status=in_progress] [data-id='#{en_cours.id}']", 1
    assert_select "[data-testid=builder-roadmap-column][data-status=delivered] [data-id='#{livree.id}']", 1
    assert_select "[data-testid=builder-roadmap-column][data-status=delivered] [data-id='#{vieille.id}']", 0

    # Le tri : la demande votée passe devant celle qui ne l'est pas.
    cartes = css_select("[data-testid=builder-roadmap-column][data-status=planned] [data-testid=builder-roadmap-card]")
    assert_equal planifiee.id.to_s, cartes.first["data-id"]
  end

  test "une colonne vide le DIT, avec sa propre phrase" do
    connecter(@membre)
    get builder_roadmap_path
    assert_select "[data-testid=builder-roadmap-empty]", 3
    assert_includes response.body, "Rien de planifié pour l"
  end

  # ── ISC-1160 — les Nouveautés et le point ──────────────────────────────────

  test "les Nouveautés groupent par jour, nomment le demandeur et rendent le mot de livraison" do
    livree = composer!(creator: @auteur, titre: "La recherche ignore les accents")
    livree.recordable.transition!(to: "planned", by: @batisseur)
    livree.recordable.transition!(to: "in_progress", by: @batisseur)
    livree.recordable.vote!(@membre)
    livree.recordable.transition!(to: "delivered", by: @batisseur,
                                  note: "C'est en ligne : « éclaircie » trouve maintenant « eclaircie ».")

    connecter(@membre)
    get builder_news_path
    assert_response :success
    assert_select "[data-testid=builder-news-day]", 1
    assert_select "[data-testid=builder-news-entry][data-id='#{livree.id}']", 1
    assert_select "[data-testid=builder-news-asked-by]", text: /demandé par/
    assert_includes response.body, "et 1 autre personne"
    assert_select "[data-testid=builder-news-note]", 1
    assert_includes response.body, "trouve maintenant"
  end

  # Refonte, étape 1 (2026-10-14) — le Builder est GELÉ et quitte le sélecteur
  # d'apps, où vivait son badge des nouveautés : plus de badge, mais la page
  # des nouveautés répond toujours et la visite reste notée.
  test "Builder gelé : plus de badge au sélecteur, la page des nouveautés répond" do
    3.times { |i| livrer!(creator: @auteur, titre: "Livrée #{i}") }

    connecter(@membre)
    get builder_requests_path
    assert_select "[data-testid=builder-news-badge]", 0

    get builder_news_path
    assert_response :success
    assert_not_nil @membre.reload.builder_news_seen_at
  end

  test "la réouverture par l'auteur se lit AUTREMENT dans « Hey ! »" do
    demande = livrer!(creator: @membre)
    demande.recordable.reject_resolution!(by: @membre)

    connecter(@batisseur)
    get panneau_notifications_path
    assert_response :success
    assert_select "[data-testid=notif-builder-status]", { text: /rouverte/i },
      "« ce n'est pas réglé » n'est pas la même nouvelle que « ça avance »"
  end

  test "la ligne des nouveautés apparaît dans la modale de capture, et disparaît après lecture" do
    livrer!(creator: @auteur)
    connecter(@membre)

    get new_builder_request_path(modal: 1)
    assert_response :success
    assert_select "[data-testid=builder-capture-news]", 1

    get builder_news_path
    get new_builder_request_path(modal: 1)
    assert_select "[data-testid=builder-capture-news]", 0
  end

  # ── ISC-1164 — le tableau de bord ──────────────────────────────────────────

  test "le tableau de bord demande le grant, et rend ses chiffres" do
    livrer!(creator: @auteur)

    connecter(@membre)
    get builder_dashboard_path
    assert_redirected_to builder_root_path

    connecter(@batisseur)
    get builder_dashboard_path
    assert_response :success
    assert_select "[data-testid=builder-dashboard-status]", BuilderRequest::STATUSES.size
    assert_select "[data-testid=builder-dashboard-metric][data-metric=median_delivery]", 1
    assert_select "[data-testid=builder-dashboard-unanswered-link][href=?]", builder_requests_path(unanswered: 1)
  end

  test "la navigation de la lentille montre deux entrées de plus aux bâtisseurs" do
    connecter(@membre)
    get builder_requests_path
    assert_select "[data-testid=builder-nav-roadmap]", 1
    assert_select "[data-testid=builder-nav-news]", 1
    assert_select "[data-testid=builder-nav-dashboard]", 0
    assert_select "[data-testid=builder-nav-tags]", 0

    connecter(@batisseur)
    get builder_requests_path
    assert_select "[data-testid=builder-nav-dashboard]", 1
    assert_select "[data-testid=builder-nav-tags]", 1
  end

  private

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def composer!(creator:, titre: "Une demande", kind: "bug")
    Recording.compose!(bucket: @projet, creator: creator,
                       recordable: BuilderRequest.new(kind: kind), title: titre)
  end

  def livrer!(creator:, titre: "Une demande livrée")
    demande = composer!(creator: creator, titre: titre)
    demande.recordable.update_columns(status: "in_progress")
    demande.recordable.transition!(to: "delivered", by: @batisseur)
    demande
  end
end
