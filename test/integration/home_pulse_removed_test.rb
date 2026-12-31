require "test_helper"

# #879 — Michael, 2026-08-24 : « Page d'accueil Projecto : retire cet élément
# "1 personne au travail aujourd'hui — voici ce qui pousse." »
#
# L'élément alternait entre deux messages. C'est l'élément ENTIER qui part :
# ne retirer que la variante citée n'afficherait plus jamais que « Tout est
# calme aujourd'hui », un message qui deviendrait mensonger dès que quelqu'un
# travaille.
#
# Un retrait se teste mal par la seule absence : un test qui vérifie « le texte
# n'est pas là » passe aussi quand la page est cassée. On assert donc le COUPLE
# — l'accueil se rend vraiment, ET le texte n'y figure plus.
class HomePulseRemovedTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    # Un projet VISIBLE : sans lui l'accueil n'a ni grille ni activité, et
    # l'absence du paragraphe ne prouverait rien.
    @project = Project.create!(hub: @hub, name: "Verger conservatoire", kind: "circle",
                              access: "all_access", creator: @user)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def home!
    get root_path(ancienne: 1)
    assert_response :success
    # La preuve que la page VIT, sans quoi l'absence ne prouverait rien.
    assert_select "h1", minimum: 1
    assert_select "[data-testid=jump-hint]", 1
    assert_includes response.body, "Verger conservatoire"
  end

  test "l'accueil ne porte plus le paragraphe du pouls — hub calme" do
    Event.where(bucket_id: @hub.projects.select(:id)).update_all(created_at: 40.days.ago)
    home!
    assert_select "p", { text: /au travail aujourd'hui/, count: 0 }
    assert_select "p", { text: /Tout est calme aujourd'hui/, count: 0 }
  end

  test "l'accueil ne porte plus le paragraphe du pouls — quelqu'un a travaillé aujourd'hui" do
    # C'est la branche que Michael voyait, et celle qu'un décor vide ne
    # traverse jamais.
    Event.create!(bucket: @project, target: @project.recordings.first || @project,
                  actor: @user, action: "updated", created_at: 1.hour.ago)
    home!
    assert_select "p", { text: /au travail aujourd'hui/, count: 0 }
    assert_select "p", { text: /voici ce qui pousse/, count: 0 }
  end

  test "les clés i18n du pouls ont disparu" do
    assert_raises(I18n::MissingTranslationData) { I18n.t("home.pulse_calm", raise: true) }
    assert_raises(I18n::MissingTranslationData) { I18n.t("home.pulse_active", count: 1, raise: true) }
  end
end
