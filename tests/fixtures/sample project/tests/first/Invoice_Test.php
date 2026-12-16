<?php

namespace Fixture\First_Area;

use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\TestCase;

final class Invoice_Test extends TestCase
{
    public static function totals(): array
    {
        return ['standard rate' => [2, 3, 5], [1, 4, 5]];
    }

    #[DataProvider('totals')]
    public function test_total(int $net, int $tax, int $total): void
    {
        self::assertSame($total, $net + $tax);
    }

    public function test_total_extra(): void
    {
        self::assertSame(1, 2 - 1);
    }
}
