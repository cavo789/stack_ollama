Review this function.

```php
<?php

function paginate(array $items, int $page, int $perPage = 10): array
{
    $total  = count($items);
    $pages  = intdiv($total, $perPage);
    $page   = max(1, min($page, $pages));
    $offset = $page * $perPage;

    return [
        'items' => array_slice($items, $offset, $perPage),
        'page'  => $page,
        'pages' => $pages,
    ];
}
```
