# Creates root's personal access token, and writes it where Terraform reads it:
#
#   secrets/terraform.token   Terraform configures GitLab with it (gitlab.tf)
#
# GitLab runs this after every start. A token whose file is there and which is
# still active is kept.
require 'securerandom'

root = User.find_by_username!('root')
path = '/secrets/terraform.token'

unless File.exist?(path) && root.personal_access_tokens.active.exists?(name: 'terraform')
  root.personal_access_tokens.active.where(name: 'terraform').find_each(&:revoke!)

  value = "glpat-#{SecureRandom.alphanumeric(32)}"
  token = root.personal_access_tokens.build(name: 'terraform', scopes: [:api], expires_at: 364.days.from_now.to_date)
  if token.respond_to?(:organization_id=) && token.organization_id.nil?
    token.organization_id = Organizations::Organization.first&.id
  end
  token.set_token(value)
  token.save!

  File.write(path, "#{value}\n", perm: 0o644)
  puts 'bootstrap: created the terraform token'
end
