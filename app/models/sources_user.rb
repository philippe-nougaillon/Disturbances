# == Schema Information
#
# Table name: sources_users
#
#  source_id :bigint           not null, primary key
#  user_id   :bigint           not null, primary key
#
# Indexes
#
#  index_sources_users_on_source_id  (source_id)
#  index_sources_users_on_user_id    (user_id)
#
class SourcesUser < ApplicationRecord
  # Clé primaire composée native de Rails (depuis 7.1), à la place de la gem composite_primary_keys.
  self.primary_key = [:source_id, :user_id]
  # Garde les adresses déjà en usage (/sources_users/3,2) : Rails écrirait 3_2 par défaut.
  self.param_delimiter = ','

  belongs_to :source
  belongs_to :user

end
