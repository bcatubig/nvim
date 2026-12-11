local t = ...

t.files({
  ['terraform/main.tf'] = 'locals {\n  name = "check"\n}\n',
})

t.check('A Terraform file gets the Terraform language server', function()
  t.need('terraform-ls')
  t.attached(t.open('terraform/main.tf'), 'terraformls')
end)
