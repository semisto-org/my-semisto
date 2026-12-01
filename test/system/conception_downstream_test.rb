require "application_system_test_case"

# Epic #1014, Phase 3 (ISC-847) — « l'aval » au navigateur, dans le shell PROJECTO.
#
# Ce que ce banc éprouve et qu'aucun test d'intégration ne dit : les trois écrans
# que la phase déménage — devis, suivi de vie, photos de chantier — rendent
# vraiment dans le shell du projet (barre permanente, fil « Projet › Conception »,
# barre du bas), et l'on passe de l'un à l'autre sans changer d'Accueil. C'était
# tout le grief de l'epic : un designer qui passait de l'équipe de son chantier à
# son devis changeait de shell.
#
# Le décor est SANS grant `conceptio` à dessein : la garde est l'appartenance au
# projet (ISC-844), et un grant laissé là masquerait une porte restée dans la
# lentille.
class ConceptionDownstreamSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.where(user: @user, hub: @hub, interface: "conceptio").destroy_all
    @design = Project.create!(hub: @hub, name: "Jardin-forêt de Bioul", kind: "design",
                              creator: @user, access: "invite_only")
    @design.project_memberships.find_or_create_by!(user: @user)
    @design.install_tool!(kind: "plan", creator: @user)

    # Un devis chiffré, avec ses lignes : un devis vide rendrait le même écran
    # creux et ne dirait rien de la page qu'on prétend vérifier.
    @devis = Recording.compose!(bucket: @design, creator: @user,
                                recordable: Quote.new(version: 1, vat_rate: "21", valid_until: Date.current + 30),
                                title: "Devis — Jardin-forêt de Bioul")
    [ [ "Conception du jardin-forêt", 1, "forfait", 185_000 ],
      [ "Plants (strate arborée)", 24, "plant", 2_400 ],
      [ "Plantation encadrée", 3, "jour", 45_000 ] ].each_with_index do |(desc, qty, unit, cents), i|
      Recording.compose!(bucket: @design, creator: @user, parent: @devis,
                         recordable: QuoteLine.new(description: desc, quantity: qty, unit: unit,
                                                   unit_price_cents: cents, position: i),
                         title: desc)
    end

    # Le suivi de vie : une visite et une intervention, pour que ses registres
    # portent quelque chose.
    Recording.compose!(bucket: @design, creator: @user,
                       recordable: FollowUpVisit.new(happened_on: Date.current - 20, kind: "seasonal",
                                                     notes: "Reprise bonne sur toute la strate arbustive."),
                       title: "Visite saisonnière")
    Recording.compose!(bucket: @design, creator: @user,
                       recordable: Intervention.new(happened_on: Date.current - 40, kind: "mulching",
                                                    notes: "Paillage BRF sur les fruitiers."),
                       title: "Paillage")
  end

  test "devis, suivi et photos de chantier s'ouvrent dans le shell Projecto" do
    sign_in_as @user

    # ── La liste des devis ───────────────────────────────────────────────────
    visit project_quotes_path(@design)
    assert_selector "[data-testid=perma-toolbar]"
    assert_selector "[data-testid=perma-crumbs] a", text: "Jardin-forêt de Bioul"
    assert_selector "[data-testid=new-quote]"
    assert_text "Devis — Jardin-forêt de Bioul"
    screenshot_fullpage("conception-devis-liste")

    # ── La fiche d'un devis, ses lignes et ses totaux ────────────────────────
    visit project_quote_path(@design, @devis)
    assert_selector "[data-testid=quote-lines]"
    assert_selector "[data-testid=quote-total]"
    assert_selector "[data-testid=perma-toolbar]"
    screenshot_fullpage("conception-devis-fiche")

    # ── Le suivi de vie ──────────────────────────────────────────────────────
    visit project_follow_up_path(@design)
    assert_selector "[data-testid=perma-toolbar]"
    assert_selector "[data-testid=planted-input]"
    assert_text "Paillage BRF sur les fruitiers."
    screenshot_fullpage("conception-suivi")

    # ── Les photos de chantier ───────────────────────────────────────────────
    # Immich n'est pas configuré en test : la page doit le DIRE et rendre quand
    # même son shell — c'est précisément ce qu'on vérifie ici.
    visit project_worksite_photos_path(@design)
    assert_selector "[data-testid=perma-toolbar]"
    assert_selector "[data-testid=perma-crumbs] a", text: "Jardin-forêt de Bioul"
    screenshot_fullpage("conception-photos")
  end
end
