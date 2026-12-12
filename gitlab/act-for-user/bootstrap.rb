# Creates root's two personal access tokens, and writes each where Terraform
# reads it:
#
#   secrets/terraform.token   Terraform configures GitLab with it (gitlab.tf)
#   secrets/warden.token      Warden's gitlab-admin source, which rotates it
#
# GitLab runs this after every start. A token whose file is there and which is
# still active is kept, rotated or not.
require 'securerandom'

root = User.find_by_username!('root')

%w[terraform warden].each do |name|
  path = "/secrets/#{name}.token"
  next if File.exist?(path) && root.personal_access_tokens.active.exists?(name: name)

  root.personal_access_tokens.active.where(name: name).find_each(&:revoke!)

  value = "glpat-#{SecureRandom.alphanumeric(32)}"
  token = root.personal_access_tokens.build(name: name, scopes: [:api], expires_at: 364.days.from_now.to_date)
  if token.respond_to?(:organization_id=) && token.organization_id.nil?
    token.organization_id = Organizations::Organization.first&.id
  end
  token.set_token(value)
  token.save!

  File.write(path, "#{value}\n", perm: 0o644)
  puts "bootstrap: created the #{name} token"
end
