require "test_helper"

class Mailboxes::SignatureTest < ActiveSupport::TestCase
  def read(name, text) = Mailboxes::Signature.new(name: name, text: text).to_h.compact

  test "the lines under the name give the organisation, the phone and the town" do
    text = <<~TXT
      Bonjour,

      Notre école a 1200 élèves et un terrain à Namur. Rappelez-moi demain.

      Belle journée,
      Hélène Marchal
      Directrice
      École des Tilleuls
      Rue du Moulin 12, 5000 Namur
      Tél. : +32 (0)470 12 34 56
      https://ecole.exemple.org
    TXT
    assert_equal({ first_name: "Hélène", last_name: "Marchal", organisation: "École des Tilleuls", phone: "+32 (0)470 12 34 56", city: "Namur" }, read("Hélène Marchal", text))
  end

  test "the organisation may stand beside the name" do
    assert_equal "Ferme du Verger", read("Paul Durand", "Voici.\n\nPaul Durand - Ferme du Verger\n0470/12.34.56")[:organisation]
    assert_equal "0470/12.34.56", read("Paul Durand", "Voici.\n\nPaul Durand - Ferme du Verger\n0470/12.34.56")[:phone]
  end

  test "names come in every order" do
    assert_equal({ first_name: "Hélène", last_name: "Marchal" }, read("MARCHAL Hélène", ""))
    assert_equal({ first_name: "Hélène", last_name: "Marchal" }, read("Marchal, Hélène", ""))
    assert_equal({ first_name: "Hélène", last_name: "Le Grand" }, read("Hélène Le Grand", ""))
    assert_equal({ first_name: "Hélène" }, read("Hélène", ""))
    assert_equal({}, read("helene@exemple.org", ""))
    assert_equal({}, read(nil, nil))
  end

  test "a sender who is an organisation gives no first name" do
    assert_equal({ organisation: "Commune de Beauval", phone: "081 00 00 00" }, read("Commune de Beauval", "Cordialement,\nService des espaces verts\n081 00 00 00"))
  end

  test "nothing is taken from the message itself, nor from a role or a number" do
    assert_equal({ first_name: "Paul", last_name: "Durand" }, read("Paul Durand", "Mon école est à 5000 Namur, appelle le 0470 12 34 56."))
    assert_equal({ first_name: "Paul", last_name: "Durand" }, read("Paul Durand", "Merci,\nPaul Durand\nResponsable\nBE 0123.456"))
  end

  test "the history Outlook leaves underneath is somebody else's signature" do
    text = "Belle journée,\n\nDe : Équipe Exemple <equipe@exemple.org>\nEnvoyé : jeudi 10 décembre 2026 12:46\nÀ : Paul Durand\nObjet : Bonjour\n\nCordialement,\nFerme Exemple\n+32 470 00 00 00"
    assert_equal({ first_name: "Paul", last_name: "Durand" }, read("Paul Durand", text))
  end

  test "a sentence, a file or an enterprise number is not a signature" do
    [ "Je vous partage la page web dès que possible.", "Visitez mon site pour voir tous les services possibles", "Objet : Re: formations, collectif",
      "Non disponible le mercredi", "Groupe 1 - 13 Juin.pdf", "Bureau", "0123.456.749", "Le 7 5000 Mars 2026" ].each do |line|
      assert_equal({ first_name: "Paul", last_name: "Durand" }, read("Paul Durand", "Merci,\nPaul Durand\n#{line}"), line)
    end
  end

  test "the name may carry the organisation" do
    assert_equal({ first_name: "Paul", last_name: "Durand", organisation: "Ferme du Verger" }, read("Paul Durand - Ferme du Verger", ""))
    assert_equal({ first_name: "Paul", last_name: "Durand", organisation: "Beauval" }, read("Paul Durand | Beauval", ""))
  end
end
