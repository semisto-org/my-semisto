require "test_helper"

# T8 Réunions (ISC-835) — LE GABARIT DE COMPTE RENDU, et sa règle de priorité :
# celui du TYPE prime, celui du hub sert de défaut, et un gabarit n'est jamais
# collé au prompt système comme un savoir ordinaire.
class NovaSkillMinutesTemplateTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
    @semisto_day = @hub.meeting_types.create!(name: "Semisto Day")
    @ca = @hub.meeting_types.create!(name: "Conseil d'administration")
  end

  def gabarit(titre, type: nil, hub: @hub, enabled: true)
    NovaSkill.create!(hub: hub, title: titre, kind: NovaSkill::MINUTES_TEMPLATE,
                      meeting_type: type, enabled: enabled, body: "## Sections\nPlan attendu.")
  end

  test "sans aucun gabarit, le résolveur ne rend rien — le job rédige au plan par défaut" do
    assert_nil NovaSkill.minutes_template_for(@hub, @semisto_day)
    assert_nil NovaSkill.minutes_template_for(@hub, nil)
  end

  test "le gabarit du hub sert de défaut à tous les types" do
    defaut = gabarit("Compte rendu Semisto")
    assert_equal defaut, NovaSkill.minutes_template_for(@hub, nil)
    assert_equal defaut, NovaSkill.minutes_template_for(@hub, @semisto_day)
    assert_equal defaut, NovaSkill.minutes_template_for(@hub, @ca)
  end

  test "le gabarit d'un TYPE prime sur celui du hub — et seulement pour ce type" do
    defaut = gabarit("Compte rendu Semisto")
    du_type = gabarit("Compte rendu Semisto Day", type: @semisto_day)

    assert_equal du_type, NovaSkill.minutes_template_for(@hub, @semisto_day)
    assert_equal defaut, NovaSkill.minutes_template_for(@hub, @ca), "l'autre type garde le défaut"
    assert_equal defaut, NovaSkill.minutes_template_for(@hub, nil), "sans type, le défaut"
  end

  test "un gabarit désactivé ne s'applique pas — le défaut du hub reprend la main" do
    defaut = gabarit("Compte rendu Semisto")
    gabarit("Brouillon", type: @semisto_day, enabled: false)

    assert_equal defaut, NovaSkill.minutes_template_for(@hub, @semisto_day)
  end

  test "aucune fuite inter-hubs : le gabarit d'un hub ne sert jamais l'autre" do
    gabarit("Compte rendu Semisto")
    assert_nil NovaSkill.minutes_template_for(@autre_hub, nil)
  end

  test "sans hub, pas de gabarit — on ne devine pas à qui appartient un compte rendu" do
    gabarit("Compte rendu Semisto")
    assert_nil NovaSkill.minutes_template_for(nil, @semisto_day)
  end

  test "un gabarit N'ENTRE PAS dans le catalogue collé au prompt système" do
    savoir = NovaSkill.create!(hub: @hub, title: "Tarifs pépinière", body: "Un tarif.")
    gabarit("Compte rendu Semisto")

    assert_equal [ savoir ], NovaSkill.for_hub(@hub).to_a
    refute_includes NovaSkills.load(@hub), "Compte rendu Semisto",
                    "le plan d'un compte rendu n'a rien à dire dans un chat"
    assert_includes NovaSkills.load(@hub), "Tarifs pépinière"
  end

  test "un savoir ordinaire ne vise aucun type de réunion" do
    skill = NovaSkill.new(hub: @hub, title: "Tarifs", kind: NovaSkill::SAVOIR, meeting_type: @semisto_day)
    refute skill.valid?
    assert skill.errors[:meeting_type].any?
  end

  test "un gabarit ne vise que les types de SON hub — l'isolation ne se délègue pas au select" do
    etranger = @autre_hub.meeting_types.create!(name: "Réunion voisine")
    skill = NovaSkill.new(hub: @hub, title: "CR", kind: NovaSkill::MINUTES_TEMPLATE, meeting_type: etranger)
    refute skill.valid?
    assert skill.errors[:meeting_type].any?
  end
end
