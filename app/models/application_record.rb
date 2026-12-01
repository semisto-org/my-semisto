class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class

  include Scoped # ISC-204 — régimes de scope (hub / global / member) déclarés par modèle
end
