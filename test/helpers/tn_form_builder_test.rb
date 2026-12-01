require "test_helper"

# Épingle la STRUCTURE du système de formulaires Terranova (TnFormBuilder) : un
# champ = .field { .field-label + contrôle de la charte + .field-hint + .field-error },
# erreurs inline liées au champ (aria-invalid + aria-describedby), submit primaire.
# Si ce test casse, c'est le langage de formulaire de TOUTE l'app qui a bougé —
# voir docs/design-direction-basecamp.md § Formulaires.
class TnFormBuilderTest < ActionView::TestCase
  include FormsHelper
  include ActionText::TagHelper # rich_text_row — hors pile vue complète, le helper Trix manque

  test "text_row rend label + contrôle charte + hint dans un .field" do
    hub = Hub.new(name: "Wallonie")
    concat tn_form_with(model: hub, url: "/x") { |f|
      f.text_row :name, label: "Nom du hub", hint: "Visible par tous les membres."
    }

    assert_select "form .field", 1 do
      assert_select "label.field-label", text: "Nom du hub"
      assert_select "input.input[name=?][value=?]", "hub[name]", "Wallonie"
      assert_select "p.field-hint", text: "Visible par tous les membres."
      assert_select "p.field-error", 0
    end
  end

  test "l'erreur est inline, sous le champ, et câblée en ARIA" do
    hub = Hub.new
    hub.errors.add(:name, "doit être renseigné")
    concat tn_form_with(model: hub, url: "/x") { |f| f.text_row :name, label: "Nom" }

    assert_select ".field p.field-error#hub_name_error", text: /doit être renseigné/
    assert_select "input.input[aria-invalid=true][aria-describedby=?]", "hub_name_error"
  end

  test "select_row, check_row et la taille compacte suivent la charte" do
    hub = Hub.new
    concat tn_form_with(model: hub, url: "/x") { |f|
      f.select_row(:default_locale, [ [ "Français", "fr" ] ], label: "Langue", size: :sm) +
        f.check_row(:name, label: "Cocher pour valider")
    }

    assert_select ".field select.select-sm[name=?]", "hub[default_locale]"
    assert_select "label.field-check input.checkbox[type=checkbox]"
    assert_select "label.field-check span", text: "Cocher pour valider"
  end

  test "submit est le bouton primaire de la charte ; actions regroupe le pied" do
    hub = Hub.new
    concat tn_form_with(model: hub, url: "/x") { |f|
      f.actions { f.submit "Enregistrer" }
    }

    assert_select ".form-actions input[type=submit].btn.btn-primary[value=?]", "Enregistrer"
  end

  # #252 — le composant date+heure : DEUX contrôles natifs (date, heure) sous un
  # label unique, nommés `<attr>_date` / `<attr>_time` (recombinés contrôleur via
  # combine_date_time!). Remplace datetime-local (US mm/dd/yyyy + AM/PM) partout.
  test "date_time_row rend deux contrôles date + heure sous un seul label" do
    concat tn_form_with(url: "/x", scope: :event) { |f|
      f.date_time_row :starts_at, label: "Début", value: Time.zone.parse("2026-07-10 09:30")
    }

    assert_select ".field", 1 do
      assert_select "label.field-label", text: "Début"
      assert_select "input.input[type=date][name=?][value=?]", "event[starts_at_date]", "2026-07-10"
      assert_select "input.input[type=time][name=?][value=?]", "event[starts_at_time]", "09:30"
      assert_select "input[type=datetime-local]", 0
    end
  end

  test "date_time_row sans valeur rend deux contrôles vides" do
    concat tn_form_with(url: "/x", scope: :event) { |f| f.date_time_row :ends_at, label: "Fin" }

    assert_select "input[type=date][name=?]:not([value])", "event[ends_at_date]"
    assert_select "input[type=time][name=?]:not([value])", "event[ends_at_time]"
  end

  test "telephone_row rend un contrôle tel de la charte" do
    contact = Contact.new(phone: "+32 470 00 00 00")
    concat tn_form_with(model: contact, url: "/x") { |f| f.telephone_row :phone, label: "Téléphone" }

    assert_select ".field input.input[type=tel][name=?][value=?]", "contact[phone]", "+32 470 00 00 00"
  end

  test "sans modèle (params plats), le label reste associé au contrôle" do
    concat tn_form_with(url: "/x") { |f|
      f.text_row :name, label: "Nom", hint: "Optionnel."
    }

    # Rails donne l'id nu ("name") aux contrôles hors scope — le label doit pointer dessus.
    assert_select "label.field-label[for=name]", text: "Nom"
    assert_select "input.input#name[name=name][aria-describedby=name_hint]"
    assert_select "p.field-hint#name_hint", text: "Optionnel."
  end

  # Éditeur riche partout (règle produit 2026-07-07, Lexxy depuis #730) : le
  # contenu libre s'édite en riche, dans la même structure de champ que le
  # reste de la charte — barre posée en FRÈRE avant l'éditeur (contrat du
  # partial partagé).
  test "rich_text_row rend l'éditeur Lexxy dans la structure de champ" do
    contact = Contact.new
    # Pas de concat/assert_select ici : le render du PARTIAL (au cœur de
    # rich_text_row) remplace le buffer de sortie d'ActionView::TestCase, et
    # `rendered` perd le formulaire. On asserte la chaîne retournée.
    out = tn_form_with(model: contact, url: "/x") { |f| f.rich_text_row :notes, label: "Notes" }
    doc = Nokogiri::HTML5.fragment(out)

    field = doc.css(".field")
    assert_equal 1, field.size
    assert_equal "Notes", doc.css("label.field-label").text
    assert_equal 1, doc.css("lexxy-editor").size
    assert_equal 1, doc.css("lexxy-toolbar").size
    # Lexxy ne pose pas d'input caché côté serveur : l'élément est form-associated
    # et porte lui-même le name du champ.
    assert_equal 1, doc.css("lexxy-editor[name='contact[notes]']").size
    # Le contrat du partial : la barre est le FRÈRE posé AVANT l'éditeur.
    editeur = doc.css("lexxy-editor").first
    assert_equal "lexxy-toolbar", editeur.previous_element&.name
  end
end
