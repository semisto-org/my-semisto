require "test_helper"

# Probe de couverture du champ « Filtrer… » (Basecamp le pose sur CHACUN de ses
# écrans de liste : To-dos, Docs & Files, Card Table, Message Board, Calendar).
#
# Écrite après m'être trompé deux fois en relevant l'état par `grep` : le tableau
# de cartes avait bien son filtre, le grep ne le voyait pas. Cette probe OUVRE
# chaque écran et regarde ce qu'il rend — la seule façon de ne pas se raconter
# d'histoires sur ce qui est livré.
class ListFilterCoverageTest < ActionDispatch::IntegrationTest
  # Écrans de liste et leur fabrique. La clé est le nom de l'outil.
  # Le Calendrier de projet n'est plus un écran (2026-10-29) : il renvoie au
  # calendrier du hub, qui porte son propre filtre.
  SCREENS = %w[todoset vault card_table message_board inbox questionnaire].freeze

  # Écrans sans filtre de vue, avec la raison ou la dette.
  #
  # Établi en OUVRANT chaque écran, après deux relevés faux : un `grep` qui ne
  # voyait qu'une orthographe de helper, puis une première version de cette probe
  # qui comptait le champ de recherche du GABARIT (le menu « Aller à », présent
  # partout) et passait donc sur des écrans sans aucun filtre.
  NO_FILTER = {
    # Ces deux-là ne sont PAS comparables : le Basecamp de Michael n'a ni
    # Email Forwards ni Automatic Check-ins activés sur son projet. On ne sait
    # donc pas s'ils portent « Filter… » chez eux — et l'inventer serait
    # présenter une supposition comme de la parité.
    "inbox" => "non comparable (outil absent du Basecamp de référence) ; retrouver un courriel par son objet reste utile en soi",
    "questionnaire" => "non comparable (outil absent du Basecamp de référence) ; la liste des questions d'un check-in est courte"
  }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  def screen_path(kind)
    root = @project.install_tool!(kind: kind, creator: @user).root_recording
    case kind
    when "todoset"       then todoset_path(root)
    when "vault"         then vault_path(root)
    when "card_table"    then card_table_path(root)
    when "message_board" then message_board_path(root)
    when "inbox"         then inbox_path(root)
    when "questionnaire" then questionnaire_path(root)
    end
  end

  test "chaque écran de liste offre « Filtrer… », ou dit pourquoi il n'en a pas" do
    sans_filtre = SCREENS.reject do |kind|
      path = screen_path(kind)
      get path
      assert_response :success, "#{kind} : l'écran doit répondre"
      # ⚠️ Le gabarit porte DÉJÀ un `input[type=search][name=q]` : celui du menu
      # « Aller à », présent sur toutes les pages. Ma première version de cette
      # probe le comptait — elle passait donc partout, y compris là où aucun
      # filtre n'existait. Elle ne prouvait rien.
      #
      # Un filtre de VUE se distingue par sa destination : il poste sur l'écran
      # lui-même, quand la recherche globale poste sur /search.
      # Deux noms de paramètre coexistent pour la MÊME affordance : `q` sur le
      # calendrier, le message board et To-dos ; `filter` sur le tableau de
      # cartes. C'est la dérive que le partial partagé doit finir par absorber —
      # la probe l'accepte en attendant plutôt que d'ignorer un filtre réel.
      css_select("form[action='#{path}'] input[type=search][name=q]").any? ||
        css_select("form[action='#{path}'] input[type=search][name=filter]").any?
    end

    inattendus = sans_filtre - NO_FILTER.keys
    assert_empty inattendus,
      "ces écrans de liste n'offrent pas « Filtrer… » : #{inattendus.join(', ')}. " \
      "Monte shared/_list_filter, ou déclare-les dans NO_FILTER avec la raison."

    # Filet inverse : une exception qui a gagné son filtre doit sortir de la liste.
    migres = NO_FILTER.keys - sans_filtre
    assert_empty migres, "ces écrans ont désormais un filtre : sors-les de NO_FILTER (#{migres.join(', ')})"
  end

  test "chaque exception porte une raison écrite" do
    muettes = NO_FILTER.reject { |_k, reason| reason.to_s.strip.length > 10 }
    assert_empty muettes.keys, "une exception sans raison est un oubli déguisé : #{muettes.keys.join(', ')}"
  end
end
