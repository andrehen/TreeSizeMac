<p align="center">
  <img src="TreeSizeMac/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" width="112" alt="Ícone do TreeSizeMac">
</p>

# TreeSizeMac

Descubra quais pastas ocupam mais espaço no Mac e quais concentram mais arquivos. O TreeSizeMac analisa uma pasta ou unidade e organiza o resultado em uma árvore expansível, do maior para o menor.

O aplicativo é escrito em Swift e SwiftUI. A análise acontece localmente, com acesso somente para leitura. Você pode acompanhar o progresso e cancelar a varredura a qualquer momento.

## Como usar

1. Clique em **Escolher pasta ou unidade** ou pressione **⌘O**.
2. Quando a análise terminar, expanda uma pasta para ver como o espaço se distribui entre os itens dentro dela.
3. Clique em **Arquivos** para identificar pastas com muitos arquivos pequenos, como `node_modules`. Clique em **Ocupado** para voltar à ordenação por tamanho. Um segundo clique na mesma coluna inverte a ordem.
4. Clique com o botão direito em um item e escolha **Mostrar no Finder** para localizá-lo.

### Exemplo de resultado

Valores ilustrativos para uma pasta de 10 GB com 30.121 arquivos.

| Nome | Arquivos | Fração do total | Ocupado ↓ |
| --- | ---: | ---: | ---: |
| ▾ Projetos | 30.120 | 70% | 7 GB |
| ↳ node_modules | 30.000 | 50% | 5 GB |
| ↳ src | 120 | 20% | 2 GB |
| backup.zip | — | 30% | 3 GB |

A coluna **Arquivos** soma os arquivos da pasta e de todas as subpastas. A **Fração do total** usa a seleção inicial como referência em todos os níveis. No exemplo, os 5 GB de `node_modules` já fazem parte dos 7 GB de `Projetos`.

### Atalhos

| Tecla | Ação |
| --- | --- |
| ⌘O | Escolher outra pasta ou unidade |
| ⌘R | Analisar novamente o caminho selecionado |
| ↑ / ↓ | Selecionar o item anterior ou seguinte |
| → | Expandir a pasta ou selecionar o primeiro filho |
| ← | Recolher a pasta ou selecionar a pasta pai |
| Esc | Cancelar a análise ou fechar a janela de falhas |

## Como interpretar a leitura

- **Espaço ocupado** usa o tamanho alocado em disco informado pelo macOS. A varredura inclui arquivos ocultos e o conteúdo de pacotes. Links simbólicos não são seguidos.
- **Hard links** aparecem na contagem de arquivos em cada caminho. Quando o macOS fornece o identificador do arquivo, o espaço é contabilizado uma única vez. As demais entradas exibem **Já contado**.
- **Tamanhos estimados** indica ocorrências em que foi preciso usar o tamanho lógico do arquivo ou não foi possível confirmar se um hard link já havia sido contabilizado.
- **Falhas de leitura** indica que o resultado pode estar incompleto. Clique no contador para ver os caminhos afetados e os motivos. Se uma pasta inteira estiver inacessível, seus arquivos podem ficar fora dos totais.

## Compilar e executar

O projeto tem como destino mínimo o **macOS 26.2**. A compilação foi testada com **Xcode 26.3**. Não há dependências externas.

### Pelo Terminal (Release)

Com o Xcode completo instalado, abra-o uma vez para concluir a configuração. Depois, execute no Terminal em uma pasta onde queira clonar o projeto.

```sh
git clone https://github.com/andrehen/TreeSizeMac.git
cd TreeSizeMac
./build.sh
open build/Release/TreeSizeMac.app
```

O [script](build.sh) usa a saída padrão do `xcodebuild`, compila em **Release** e verifica a assinatura local. O aplicativo fica em **`build/Release/TreeSizeMac.app`** dentro do repositório. Para usá-lo fora dessa pasta, copie o arquivo `.app` pelo Finder para **Aplicativos**.

Para recompilar, execute `./build.sh` novamente na raiz do projeto. Se tiver copiado o aplicativo para **Aplicativos**, substitua a cópia pela nova versão. A pasta `build/` contém também o cache de compilação e é ignorada pelo Git.

### Pelo Xcode

1. Na raiz do repositório, abra `TreeSizeMac.xcodeproj` no Xcode.
2. Selecione o esquema **TreeSizeMac** e o destino **My Mac**.
3. Pressione **⌘R** para compilar e executar.

## Desenvolvimento

O [scanner](TreeSizeMac/DiskScanner.swift) acumula o tamanho e a quantidade de arquivos durante a mesma passagem pela árvore. A [navegação](TreeSizeMac/ExplorerNavigation.swift) mantém a seleção e as pastas expandidas ao reordenar os resultados. A [interface](TreeSizeMac/ContentView.swift) usa esses dados sem repetir a leitura do disco.

### Testes

Execute os dois programas de teste na raiz do repositório, com o Xcode instalado.

```sh
test_dir=$(mktemp -d)
swiftc -O TreeSizeMac/DiskScanner.swift Tests/ScannerTests.swift \
  -o "$test_dir/scanner" && "$test_dir/scanner"
swiftc TreeSizeMac/DiskScanner.swift TreeSizeMac/ExplorerNavigation.swift \
  Tests/ExplorerNavigationTests.swift -o "$test_dir/navigation" && "$test_dir/navigation"
```

Os testes cobrem totais recursivos, links, falhas de leitura, cancelamento, navegação, ordenação e resolução de caminhos para o Finder.

## Melhorias futuras

- **Leitura paralela controlada** — testar a varredura simultânea de diretórios independentes com diferentes limites de concorrência.
- **APIs de baixo nível do macOS** — avaliar o uso de `getattrlistbulk` para obter metadados em lote e comparar o desempenho com o método atual.
- **Consumo de memória** — medir e reduzir a memória usada para representar árvores com milhões de arquivos.
- **Benchmark integrado** — exibir a média de arquivos processados por segundo ao lado do tempo total de leitura.
