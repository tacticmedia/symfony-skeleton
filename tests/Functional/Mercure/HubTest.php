<?php

declare(strict_types=1);

namespace App\Tests\Functional\Mercure;

use PHPUnit\Framework\Attributes\TestDox;
use Symfony\Bundle\FrameworkBundle\Test\KernelTestCase;
use Symfony\Component\HttpFoundation\Request;
use Symfony\Component\HttpFoundation\Response;
use Symfony\Component\Mercure\HubInterface;
use Symfony\Component\Mercure\Update;
use Symfony\Contracts\HttpClient\HttpClientInterface;

final class HubTest extends KernelTestCase
{
    #[TestDox('The Caddy hub accepts a private update signed by the app')]
    public function testHubAcceptsSignedUpdate(): void
    {
        $hub = self::getContainer()->get(HubInterface::class);

        $updateId = $hub->publish(new Update('hub_test', 'data', private: true));

        self::assertStringStartsWith('urn:uuid:', $updateId);
    }

    #[TestDox('The Caddy hub reads the subscriber cookie under the name the app sets')]
    public function testHubReadsTheAppCookieName(): void
    {
        $hub = self::getContainer()->get(HubInterface::class);

        // The hub opens an anonymous stream when it ignores the cookie, and rejects an invalid token only when it reads it.
        $response = self::getContainer()->get(HttpClientInterface::class)->request(Request::METHOD_GET, $hub->getUrl(), [
            'query' => ['match' => 'hub_test'],
            'headers' => ['Cookie' => $hub->getCookieName().'=invalid'],
        ]);

        self::assertSame(Response::HTTP_UNAUTHORIZED, $response->getStatusCode());
    }
}
