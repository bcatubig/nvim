" The host text can be anything. Highlight only Terraform expressions.
syntax include @TerraformExpression syntax/hcl.vim
syntax region TerraformInterpolation matchgroup=Special start=/\$\@<!\${/ end=/}/ contains=@TerraformExpression
syntax region TerraformDirective matchgroup=Special start=/%\@<!%{/ end=/}/ contains=@TerraformExpression
let b:current_syntax = 'terraform-template'
