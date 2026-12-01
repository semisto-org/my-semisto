require "test_helper"

# #886 — LE GABARIT PARTAGÉ, et ce qu'il garantit.
#
# La preuve qui compte n'est pas « c'est joli » : c'est que TOUS les e-mails en
# héritent, et qu'aucune vue ne recopie l'identité. Sans ce test, la prochaine
# évolution en réalignerait trois sur dix — c'est exactement le défaut que le
# gabarit existe pour empêcher.
class GabaritEmailTest < ActionMailer::TestCase
  # Les vues HTML d'e-mail de l'app. On les découvre plutôt que de les lister :
  # une liste écrite à la main oublierait le prochain mailer, qui est justement
  # celui qu'on veut couvrir.
  VUES_HTML = Dir.glob(Rails.root.join("app/views/*_mailer/**/*.html.erb")).freeze

  # ── LE PÉRIMÈTRE DU SCAN D'IDENTITÉ, et pourquoi il n'est pas total ─────────
  #
  # #886 porte sur l'hebdo des tâches et les e-mails de NOTIFICATION de l'app
  # interne. Les mailers du PORTAIL MEMBRE — Academy, My Semisto, adhésions,
  # Conceptio — portent leur propre registre visuel, antérieur et distinct : ils
  # s'adressent à des inscrits, pas à des membres de hub, et ne doivent pas se
  # mettre à ressembler à l'app interne sans décision.
  #
  # Ils héritent quand même du GABARIT (cadre, en-tête, pied) : c'est le layout
  # qui le leur donne, sans qu'ils y pensent. Ce qui n'est pas migré, ce sont
  # leurs couleurs INTÉRIEURES — et c'est écrit ici plutôt que laissé à deviner.
  PORTAIL_MEMBRE = %w[academy_mailer my_semisto_mailer membership_mailer conceptio_mailer nurserio_mailer].freeze

  def vues_dans_le_perimetre
    VUES_HTML.reject { |f| PORTAIL_MEMBRE.any? { |m| f.include?("/#{m}/") } }
  end

  test "il y a bien des vues d'e-mail à couvrir" do
    assert_operator VUES_HTML.size, :>, 5, "le scan doit trouver les vues, sinon il ne prouve rien"
    assert_operator vues_dans_le_perimetre.size, :>, 2,
      "le périmètre du scan doit rester non vide, sinon l'exclusion l'a tout avalé"
  end

# ── L'identité vit dans le GABARIT, pas dans les vues ──────────────────────

# Le registre recopie le thème À LA MAIN — un e-mail ne peut pas lire une
# variable CSS. Une recopie dérive : au moment d'écrire ce test, SIX des huit
# valeurs ne correspondaient plus. La famille `loam` était partie sur un
# gris-mauve froid là où le thème pose un brun chaud, si bien que des e-mails
# censés « coller avec l'UI » seraient sortis dans une autre palette que l'app.
#
# Ce test lit le fichier de thème et compare. Il ne prouve pas que la palette
# est belle — il prouve qu'elle est LA MÊME des deux côtés, ce qui est tout ce
# qu'une recopie peut promettre.
test "les couleurs du registre sont CELLES du thème, pas une copie qui a dérivé" do
  theme = Rails.root.join("app/assets/tailwind/application.css").read

  # clé du registre => variable du thème
  {
    canvas: "canvas", encre: "loam-900", texte: "loam-700", doux: "loam-500",
    filet: "loam-200", marque: "brand-600", alerte: "danger-700", feuille: "feuille-600"
  }.each do |cle, variable|
    attendu = theme[/^\s*--color-#{Regexp.escape(variable)}:\s*(#[0-9a-fA-F]{3,8})/, 1]
    assert attendu, "le thème ne définit pas --color-#{variable} — la table de correspondance est périmée"
    assert_equal attendu.downcase, MailerStylesHelper::COULEURS.fetch(cle).downcase,
      "#{cle} a dérivé de --color-#{variable} : l'e-mail ne rendrait pas la couleur de l'app"
  end
end

  test "aucune vue d'e-mail ne recopie une couleur d'identité" do
    identite = MailerStylesHelper::COULEURS.values_at(:canvas, :carte, :marque, :filet, :encre)

    coupables = vues_dans_le_perimetre.select do |f|
      src = File.read(f)
      identite.any? { |hex| src.include?(hex) }
    end

    assert_empty coupables.map { |f| f.sub("#{Rails.root}/", "") },
      "l'identité se prend au registre (`tn_mail`, `tn_mail_couleur`) — un hex recopié " \
      "dans une vue est la divergence qui commence"
  end

  test "le registre de styles est branché sur TOUS les mailers" do
    # Posé sur `ApplicationMailer`, donc hérité — et non mailer par mailer, ce
    # qui laisserait le prochain sans.
    assert_includes ApplicationMailer._helpers.instance_methods, :tn_mail
    Dir.glob(Rails.root.join("app/mailers/*_mailer.rb")).each do |f|
      nom = File.basename(f, ".rb").camelize
      next if nom == "ApplicationMailer"

      classe = nom.constantize
      assert_operator classe, :<, ApplicationMailer, "#{nom} doit hériter du gabarit partagé"
    end
  end

  # ── Le gabarit tient les contraintes d'un e-mail ───────────────────────────

  test "le gabarit n'a ni feuille externe ni JavaScript" do
    src = Rails.root.join("app/views/layouts/mailer.html.erb").read
    assert_no_match(/<link[^>]+stylesheet/i, src, "aucun client mail ne charge de feuille externe")
    assert_no_match(/<script/i, src, "le JavaScript n'existe pas dans un e-mail")
    assert_no_match(/stylesheet_link_tag|javascript_include_tag/, src)
  end

  test "le gabarit reste lisible quand les images ne se chargent pas" do
    courriel = PasswordsMailer.reset(users(:one))
    corps = courriel.html_part&.body&.to_s || courriel.body.to_s

    # Le nom de la marque est du TEXTE, pas un pixel dans le logo : images
    # bloquées (le défaut chez beaucoup), le courrier dit encore d'où il vient.
    assert_includes corps, I18n.t("mailers.marque")
    assert_match(/<img[^>]+alt="/, corps, "l'image porte un `alt` explicite")
  end

  test "le gabarit pose des couleurs EXPLICITES — c'est ce qui tient en client sombre" do
    courriel = PasswordsMailer.reset(users(:one))
    corps = courriel.html_part&.body&.to_s || courriel.body.to_s

    # Un client sombre inverse le défaut, pas l'explicite. Le fond ET le texte
    # doivent donc être posés — l'un sans l'autre donne du blanc sur blanc.
    assert_includes corps, "background-color:#{MailerStylesHelper::COULEURS[:carte]}"
    assert_includes corps, "color:#{MailerStylesHelper::COULEURS[:texte]}"
  end

  test "la carte est bornée en largeur — au-delà, aucun mobile ne suit" do
    courriel = PasswordsMailer.reset(users(:one))
    corps = courriel.html_part&.body&.to_s || courriel.body.to_s
    assert_includes corps, "max-width:600px"
    # Boucle « emails utiles » (2026-09-27) : fluide SOUS la borne — sans
    # `width:100%`, l'attribut `width="600"` du layout faisait déborder la carte
    # de 234 px sur un téléphone de 390.
    assert_includes corps, "width:100%;max-width:600px"
    assert_match(/name="viewport"/, corps)
  end

  # ── Chaque e-mail a ses deux parts ─────────────────────────────────────────

  test "chaque vue HTML d'e-mail a sa jumelle TEXTE" do
    sans_texte = VUES_HTML.reject { |f| File.exist?(f.sub(".html.erb", ".text.erb")) }
    assert_empty sans_texte.map { |f| f.sub("#{Rails.root}/", "") },
      "un e-mail sans part texte tombe en spam et se lit mal en client sobre"
  end
end
