require "test_helper"

# #883 (A) — UN SEUL SYMBOLE pour le geste « Bookmark ».
#
# Michael, 2026-08-24 : « utilise l'icône "Bookmark" au lieu d'une étoile […] il
# faut rester cohérent avec ce qu'on a ailleurs ».
#
# L'assertion porte sur le TRACÉ PARTAGÉ, pas sur un nom de fichier ni sur un
# libellé : c'est ce qui empêche la divergence de revenir. Deux écrans peuvent
# très bien s'appeler pareil et dessiner autre chose — c'était précisément le
# défaut.
class BookmarkSymboleTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @projet = Project.create!(hub: @hub, name: "Verger de Yvoir", kind: "circle", creator: @user)
    @projet.project_memberships.find_or_create_by!(user: @user)
  end

  # Le tracé du signet, tel que le registre le tient. Un test qui le recopierait
  # en dur ne prouverait rien : il faut lire LA source.
  def trace_du_signet = ApplicationController.helpers.dash_icon("bookmark").to_s[/ d="([^"]+)"/, 1]

  test "l'onglet des bookmarks de la My Bar porte le signet, pas une étoile" do
    get root_path(ancienne: 1)
    assert_response :success

    onglet = css_select("[data-testid=tray-toggle-bookmarks]").first.to_s
    assert_includes onglet, trace_du_signet, "l'onglet doit rendre LE signet du registre"
    # L'étoile a un tracé reconnaissable — un polygone à dix points.
    assert_no_match(/polygon/, onglet, "plus aucune étoile ne désigne ce geste")
  end

  test "la barre permanente rend EXACTEMENT le même tracé" do
    # Session Academy : la page v1 d'un message d'un projet ordinaire est celle de l'app React (#293).
    session = session_academy!(hub: @hub, user: @user)
    board = session.install_tool!(kind: "message_board", name: "Annonces", creator: @user)
    message = Recording.compose!(bucket: session, creator: @user, parent: board.root_recording,
                                 recordable: Message.new, title: "Point météo")

    get message_path(message)
    assert_response :success
    bouton = css_select("[data-testid=pt-bookmark]").first.to_s
    assert_includes bouton, trace_du_signet,
                    "le bouton « Bookmark » et l'onglet doivent dessiner la MÊME chose"
  end

  test "aucune seconde définition du signet ne subsiste dans les vues" do
    # Le tracé est au REGISTRE. S'il réapparaît écrit à la main dans une vue,
    # c'est que la divergence est en train de revenir — et c'est exactement
    # comme ça qu'elle était née.
    coupables = Dir.glob(Rails.root.join("app/views/**/*.erb")).select do |f|
      File.read(f).include?(trace_du_signet)
    end
    assert_empty coupables.map { |f| f.sub("#{Rails.root}/", "") },
                 "le signet se rend par `dash_icon(\"bookmark\")`, il ne se redessine pas"
  end

  test "l'étoile garde son sens propre : elle épingle un PROJET en favori" do
    get root_path(ancienne: 1)
    # Le geste « favori » n'est pas le geste « signet » : lui garde son étoile,
    # et ce test le fixe pour qu'une future passe ne les fusionne pas par erreur.
    assert_select "[aria-label=?]", I18n.t("ui.ajouter_aux_favoris")
  end
end
