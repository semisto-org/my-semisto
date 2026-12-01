require "test_helper"

# ISC-1139 (#1181) — TOUT EN FRANÇAIS, D'APRÈS LE DESIGN.
#
# La parité Basecamp porte sur la fonction, jamais sur la langue (CLAUDE.md).
# Ce banc lit ce que la lentille REND — pas ses sources — parce que c'est là que
# l'anglais se voit : un `humanize` de repli, une clé i18n manquante servie par
# son `default:`, un mot recopié d'un relevé. Il n'y a pas d'autre façon de
# prouver qu'un écran parle français.
class BuilderFrenchTest < ActionDispatch::IntegrationTest
  # Les mots qui trahissent un repli : ils ne peuvent apparaître QUE si une
  # chaîne s'est inventée à partir d'un nom de classe ou d'une clé anglaise.
  # « Off » y entre après coup (#1183) : c'est EXACTEMENT le repli qu'a produit
  # `off:` nu en YAML 1.1 — la clé devient le booléen FAUX, et le bouton « Moi
  # aussi » s'est affiché « Off » à l'écran. Le mot dans cette liste est le
  # filet qui rattrapera le prochain.
  MOTS_ANGLAIS = %w[Request Status New Builder\ Request Kind Submit Off].freeze

  setup do
    @user = users(:two)
    sign_in_as @user
    post switch_hub_path(hubs(:wallonie))
    @demande = Recording.compose!(bucket: Project.builder, creator: @user,
                                  recordable: BuilderRequest.new(kind: "bug"),
                                  title: "Le tri des tâches")
  end

  test "chaque clé builder.* existe : aucune n'est servie par un repli" do
    BuilderRequest::KINDS.each do |kind|
      %w[emoji label help].each do |champ|
        assert I18n.exists?("builder.kinds.#{kind}.#{champ}", :fr), "builder.kinds.#{kind}.#{champ}"
      end
    end
    BuilderRequest::STATUSES.each do |statut|
      assert I18n.exists?("builder.statuses.#{statut}", :fr), "builder.statuses.#{statut}"
    end
    %w[index.title index.new index.tabs.all index.tabs.mine index.empty.all index.empty.mine
       index.empty.filtered index.sorts_label
       new.title new.submit edit.title form.title form.kind form.body
       flash.created flash.updated flash.not_editable tagline].each do |cle|
      assert I18n.exists?("builder.#{cle}", :fr), "builder.#{cle}"
    end
    # ISC-1147→1152 (#1183) — les clés de B3. `vote.on` et `vote.off` sont
    # nommées EN PREMIER parce qu'elles sont le piège : en YAML 1.1, `on:` et
    # `off:` nus sont les booléens VRAI et FAUX, les clés deviennent `true` et
    # `false`, et le bouton s'affiche « Off » par le repli `humanize`. C'est
    # arrivé, et c'est une capture d'écran qui l'a dit — pas un test.
    %w[vote.on vote.off vote.section vote.own_request vote.count.one
       sorts.top sorts.recent sorts.trending
       filters.any_kind filters.any_status filters.any_tag filters.any_screen
       filters.following filters.unanswered filters.apply filters.remove
       filters.results.one filters.labels.kind filters.labels.status
       filters.labels.tag filters.labels.screen filters.labels.mine
       filters.labels.following filters.labels.unanswered
       tags.title tags.none tags.add_placeholder tags.screen_title tags.screen_link
       tags.rename tags.delete tags.delete_confirm tags.count.one
       merge.open merge.title merge.submit merge.irreversible merge.confirm
       merge.banner_html merge.also_asked merge.comment_duplicate_html
       merge.comment_master_html merge.refused.self_merge
       notes.title notes.hint notes.saved].each do |cle|
      assert I18n.exists?("builder.#{cle}", :fr), "builder.#{cle}"
    end
    # ISC-1228 (#1239) — LE MÊME MOT DES DEUX CÔTÉS, seule la coche distingue
    # l'état actif. L'oracle est écrit comme une DÉRIVATION et pas comme deux
    # constantes : c'est la règle elle-même (« le mot ne change pas »), et une
    # réécriture de l'un des deux libellés sans l'autre la fait rougir.
    assert_equal "Moi aussi", I18n.t("builder.vote.off", locale: :fr)
    assert_equal "Moi aussi ✓", I18n.t("builder.vote.on", locale: :fr)
    assert_equal "#{I18n.t('builder.vote.off', locale: :fr)} ✓",
                 I18n.t("builder.vote.on", locale: :fr)
    assert I18n.exists?("activity.actions.builder.untagged", :fr)
    assert I18n.exists?("activity.actions.builder.merged", :fr)
    assert I18n.exists?("notifications.kinds.builder_merge", :fr)
    assert I18n.exists?("account.notifications.kinds.builder_merge", :fr)
    # Prêtes pour B3→B6 : un verbe d'activité inventé le soir de la livraison
    # sortirait en anglais humanisé.
    assert I18n.exists?("activity.actions.builder", :fr)
    assert I18n.exists?("everything.tools.builder_request", :fr)
  end

  test "la liste, la fiche et le formulaire ne portent aucun mot anglais de repli" do
    [ builder_requests_path, builder_request_path(@demande), new_builder_request_path ].each do |chemin|
      get chemin
      assert_response :success, chemin
      # On ne lit que le PANNEAU de la lentille : le shell porte des attributs
      # techniques (noms de contrôleurs Stimulus, `data-turbo-…`) qui sont du
      # code, pas de la langue.
      panneau = css_select("[data-panel]").to_s
      assert panneau.present?, "#{chemin} : panneau introuvable"

      MOTS_ANGLAIS.each do |mot|
        assert_not_includes texte_visible(panneau), mot,
          "#{chemin} : « #{mot} » à l'écran — une chaîne s'est inventée au lieu d'être traduite"
      end
    end
  end

  test "le statut s'affiche en français, jamais sa clé" do
    get builder_request_path(@demande)
    assert_select "[data-testid=builder-status]", text: "Nouveau"

    BuilderRequest::STATUSES.each do |statut|
      libelle = I18n.t("builder.statuses.#{statut}", locale: :fr)
      assert_not_equal statut, libelle
      assert_not_equal statut.humanize, libelle
    end
  end

  test "les quatre types portent leur emoji, leur mot et leur ligne d'aide" do
    get new_builder_request_path
    assert_response :success

    { "bug" => "Quelque chose ne marche pas",
      "need" => "Il me manque quelque chose pour travailler",
      "idea" => "Une idée pour aller plus loin",
      "question" => "Je ne sais pas comment faire" }.each do |kind, aide|
      assert_includes response.body, aide, "aide manquante pour #{kind}"
      assert_includes response.body, I18n.t("builder.kinds.#{kind}.emoji")
    end
  end

  private

  # Le texte RENDU, balises retirées : `data-testid="builder-status"` contient le
  # mot « status » et ne se lit pas à l'écran.
  def texte_visible(html) = Nokogiri::HTML.fragment(html).text
end
