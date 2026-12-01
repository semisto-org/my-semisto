# Le point d'entrée du système de formulaires Terranova : identique à form_with,
# mais avec TnFormBuilder (labels, hints, erreurs inline — voir
# app/form_builders/tn_form_builder.rb et design-direction-basecamp.md § Formulaires).
module FormsHelper
  def tn_form_with(**options, &block)
    form_with(**options, builder: TnFormBuilder, &block)
  end
end
