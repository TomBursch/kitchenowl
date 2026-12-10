# Markdown

## Ingredient pill

Ingredient pills allow you to reference ingredients from inside your recipe's description and automatically add amounts to it. It's case-insensitive and uses underscores for spaces.

```markdown
@ingredient_name
```

You can also override the item description for that occurrence by using curly braces:

```markdown
@ingredient_name{Override description. For example: 300g}
```

## Text formatting

```markdown
**Bold text**
```

```markdown
_Italic text_
```

```markdown
> quoted text is put inside a different colored rectangle
```

```markdown
# Heading level 1
## Heading level 2
### Heading level 3
#### Heading level 4
```

## Lists

```markdown
Bulleted list
- aaa
- bbb
- ccc
```

```markdown
Numbered list
1. bla bla
2. bla bla
3. bla bla
```

```markdown
Checklist
- [ ] task
- [ ] task
```

## Tables

```markdown
| Column_1 | Column_2 | .... | Column_n |
| -------- | -------- | ---- | -------- |
| Row_1    | text     | ...  | here     |
| Row_2    | text     | ...  | here     |
| ...      | ...      | ...  | ...      |
| Row_n    | text     | ...  | here     |
```
