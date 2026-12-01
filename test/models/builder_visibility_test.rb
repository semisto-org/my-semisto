require "test_helper"

# ISC-1133 (#1181) — LE TEST ANTI-FUITE de la seconde exception gouvernée.
#
# Le Terranova Builder ouvre `Recording.visible_to` et `Event.visible_to` à un
# projet qui n'est dans le hub de personne. C'est exactement le genre de brèche
# qui, mal posée, ouvrirait tout le hub produit — ou pire, ferait sauter le
# filtre de hub pour tout le monde. Ce banc dit ce qui passe ET ce qui ne passe
# pas, dans les deux sens.
#
# Il est le pendant des probes d'isolation ISC-4/40/180 : elles prouvent que
# rien ne fuit ; celle-ci prouve que rien ne fuit EN PLUS de ce qu'on a ouvert.
class BuilderVisibilityTest < ActiveSupport::TestCase
  setup do
    @wallonie = hubs(:wallonie)
    @catalunya = hubs(:catalunya)
    # `two` n'est membre QUE de la Wallonie, et n'y est pas admin : c'est le
    # lecteur ordinaire dont la vue doit être bornée. `one` est admin partout —
    # il ne prouverait rien sur l'isolation.
    @wallon = users(:two)
    @catalan = User.create!(email_address: "catalan@example.com", password: "password", first_name: "Nuria")
    Membership.create!(user: @catalan, hub: @catalunya, role: "member")

    @projet_builder = Project.builder
    @hub_produit = @projet_builder.hub
    @demande = Recording.compose!(bucket: @projet_builder, creator: @wallon,
                                  recordable: BuilderRequest.new(kind: "idea"),
                                  title: "Un tri par pertinence")
  end

  # (c) — la demande se voit des DEUX côtés, quel que soit le hub courant.
  test "une demande du Builder est visible depuis n'importe quel hub" do
    assert_includes ids(@wallon, @wallonie), @demande.id
    assert_includes ids(@catalan, @catalunya), @demande.id
  end

  # (a) — le QG du hub produit reste invisible. C'est LA fuite qu'on aurait eue
  # en ouvrant le hub plutôt que le projet.
  test "le QG du hub produit reste invisible : on a ouvert UN PROJET, pas un hub" do
    qg = @hub_produit.hq_project
    secret = Recording.compose!(bucket: qg, creator: qg.creator,
                                recordable: MessageBoard.new, title: "Interne produit")

    assert_not_includes ids(@wallon, @wallonie), secret.id
    assert_not_includes ids(@catalan, @catalunya), secret.id
  end

  # (b) — l'isolation inter-hubs ordinaire ne bouge pas d'un iota.
  test "un recording de Catalunya reste invisible depuis la Wallonie" do
    projet = Project.create!(hub: @catalunya, name: "Hort", kind: "circle", creator: @catalan)
    ailleurs = Recording.compose!(bucket: projet, creator: @catalan,
                                  recordable: MessageBoard.new, title: "Fuite potentielle")

    assert_not_includes ids(@wallon, @wallonie), ailleurs.id
  end

  # (d) — un visiteur non connecté ne voit rien, Builder compris.
  test "sans utilisateur, l'exception ne s'applique pas" do
    assert_not_includes ids(nil, @wallonie), @demande.id
  end

  test "l'exception n'ouvre PAS la corbeille — sauf aux bâtisseurs, qui restaurent" do
    @demande.trash!

    assert_not_includes ids(@wallon, @wallonie), @demande.id
    assert_not_includes ids(@catalan, @catalunya), @demande.id

    grant!(@wallon, "builder", hub: @wallonie)
    assert_includes ids(@wallon.reload, @wallonie), @demande.id
  end

  test "Project.accessible_to n'a pas bougé : le projet builder n'y entre jamais" do
    [ [ @wallon, @wallonie ], [ @catalan, @catalunya ], [ users(:one), @wallonie ] ].each do |user, hub|
      assert_not_includes Project.accessible_to(user, hub).pluck(:id), @projet_builder.id,
        "l'exception vit dans `Recording.visible_to`, jamais dans le scope des projets"
    end
  end

  test "l'activité d'une demande se lit aussi depuis les deux hubs" do
    @demande.record_event!(actor: @wallon, action: "created")
    evenement = @demande.events.last

    assert_includes Event.visible_to(@wallon, @wallonie).pluck(:id), evenement.id
    assert_includes Event.visible_to(@catalan, @catalunya).pluck(:id), evenement.id
    assert_not_includes Event.visible_to(nil, @wallonie).pluck(:id), evenement.id
  end

  test "l'activité du QG du hub produit ne fuit pas avec elle" do
    qg = @hub_produit.hq_project
    secret = Recording.compose!(bucket: qg, creator: qg.creator,
                                recordable: MessageBoard.new, title: "Interne produit")
    secret.record_event!(actor: qg.creator, action: "created")

    assert_not_includes Event.visible_to(@wallon, @wallonie).pluck(:bucket_id), qg.id
  end

  # La forme compte autant que le résultat : un post-filtrage Ruby donnerait les
  # mêmes lignes et mentirait sur les compteurs, la pagination et les jointures.
  test "l'exception est en SQL, dans la même relation" do
    sql = Recording.visible_to(@wallon, @wallonie).to_sql

    assert_includes sql, "OR"
    assert_includes sql, "\"projects\".\"kind\" = 'builder'"
    assert_includes sql, "recordings.status = 'active'"
    # Le grant est lu DANS la requête : pas un second aller-retour par appel sur
    # un scope que presque chaque écran traverse.
    assert_includes sql, "interface_grants"
  end

  private

  def ids(user, hub) = Recording.visible_to(user, hub).pluck(:id)
end
