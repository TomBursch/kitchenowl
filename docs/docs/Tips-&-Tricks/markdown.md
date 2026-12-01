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

## Timer

Timers turn a duration in your recipe's description into a button. Tap it to start the countdown and tap it again to cancel. The timer keeps running when you leave the recipe. Once it is done, KitchenOwl rings until you dismiss it. Keep the app open for that: timers do not ring while it is closed or in the background.

```markdown
Boil the pasta for ~{8 min}
```

A number without a unit is read as minutes. You can combine hours (`h`), minutes (`min`) and seconds (`s`), or write the time like a clock:

```markdown
~{20}
~{1 h 30 min}
~{90 s}
~{2:30}
```

Optionally, name the timer by putting a label in front of the curly braces. Like ingredient pills, it uses underscores for spaces:

```markdown
~soft_eggs{6 min}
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
