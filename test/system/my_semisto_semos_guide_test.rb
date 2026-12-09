require "application_system_test_case"

# Le guide des Semos (epic #826, D32, ISC-1602) dans un vrai navigateur : depuis
# « Mes Semos », le sommaire, un chapitre et son encadré « Pour toi », le
# chapitre suivant, la recherche. Captures desktop + mobile.
class MySemistoSemosGuideSystemTest < ApplicationSystemTestCase
  include PortailEnBancSysteme
  setup do
    @hub = hubs(:wallonie)
    @member = Member.create!(email: "lou.guide@example.com", name: "Lou Martin", locale: "fr")
    @member.member_enrollments.create!(hub: @hub)
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 1, 1)))
    Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)
  end

  def freeze_animations
    page.execute_script(<<~JS)
      const style = document.createElement("style");
      style.innerHTML = "*, *::before, *::after { animation: none !important; transition: none !important; }";
      document.head.appendChild(style);
    JS
  end

  test "lire le guide : sommaire, chapitre, suivant, recherche" do
    visit my_semisto_verify_path(token: MySemisto::Token.login_link(@member))
    visit my_semisto_semos_path
    click_link I18n.t("semos.guide.open_guide")

    assert_selector "[data-testid=semos-guide-toc-item]", count: 10
    freeze_animations
    screenshot_responsive "my-semisto-semos-guide-sommaire"

    click_link I18n.t("semos.guide.chapters.demurrage.title")
    assert_selector "h1", text: I18n.t("semos.guide.chapters.demurrage.title")
    assert_selector "[data-testid=semos-guide-personal]", text: I18n.t("semos.guide.personal.next_demurrage", amount: Semos.amount(15))
    assert_no_selector "[data-testid=semos-guide-soon]" # la fonte est en service (ISC-1605)
    freeze_animations
    screenshot_responsive "my-semisto-semos-guide-fonte"

    find("[data-testid=semos-guide-next]").click
    assert_selector "h1", text: I18n.t("semos.guide.chapters.overdraft.title")
    assert_text I18n.t("semos.guide.personal.spendable", amount: "10")

    visit my_semisto_semos_guide_chapter_path("faq")
    first("[data-testid=semos-guide-question] summary").click
    assert_text I18n.t("semos.guide.chapters.faq.questions").first[:a]
    freeze_animations
    screenshot_responsive "my-semisto-semos-guide-faq"

    visit my_semisto_semos_guide_path
    fill_in I18n.t("semos.guide.search_placeholder"), with: "plancher"
    click_button I18n.t("semos.guide.search_button")
    within("[data-testid=semos-guide-results]") { assert_link I18n.t("semos.guide.chapters.overdraft.title") }
  end
end
