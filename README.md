<p align="center">
  <img src="TreeSizeMac/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" width="112" alt="Ícone do TreeSizeMac">
</p>

# TreeSizeMac

Descubra quais pastas ocupam mais espaço no Mac e quais concentram mais arquivos. O TreeSizeMac analisa uma pasta ou unidade e organiza o resultado em uma árvore expansível, do maior para o menor.

O aplicativo é escrito em Swift e SwiftUI. A análise acontece localmente, com acesso somente para leitura. Você pode acompanhar o progresso e cancelar a varredura a qualquer momento.

<p align="center">
  <img src="docs/images/treesize-mac-analise-de-pasta.png" alt="TreeSizeMac mostrando o espaço ocupado e a quantidade de arquivos de cada item da pasta Pictures">
</p>

## Como usar

Na barra de menus, abra **Idioma** (ou **Language**) e escolha **Português (Brasil)** ou **English (US)**. O aplicativo começa em português e salva a escolha neste Mac. A troca vale para a janela atual, sem reiniciar a análise. Os menus padrão do macOS e as mensagens de erro fornecidas pelo sistema podem seguir o idioma do sistema.

1. Clique em **Escolher pasta ou unidade** ou pressione **⌘O**.
2. Quando a análise terminar, expanda uma pasta para ver como o espaço se distribui entre os itens dentro dela.
3. Clique em **Arquivos** para identificar pastas com muitos arquivos pequenos, como `node_modules`. Clique em **Ocupado** para voltar à ordenação por tamanho. Um segundo clique na mesma coluna inverte a ordem.
4. Selecione um ou mais itens e pressione **⌘O** para mostrá-los no Finder. A mesma ação está disponível na barra de ferramentas e no menu de contexto. Com a lista de resultados aberta, use **⇧⌘O** para escolher outra pasta ou unidade.

### Simular a exclusão de arquivos e pastas

Selecione um item ou use **⌘ + clique** para selecionar vários. Clique com o botão direito em um dos itens selecionados e escolha **Marcar como excluído**. Se alguns já estiverem marcados, a ação marca apenas os restantes. Os ícones ficam vermelhos e os nomes aparecem riscados. A faixa de simulação soma os tamanhos dos itens marcados. O total original da análise permanece visível.

Marcar uma pasta inclui todo o conteúdo dela. Um arquivo marcado dentro dessa pasta entra na soma uma única vez e mantém sua marcação individual quando você desmarca a pasta. Use **Desmarcar como excluído** no menu do item ou **Limpar marcações** para zerar a simulação.

As marcações duram até a próxima análise. Elas não alteram arquivos nem as regras de exclusão. A estimativa usa os tamanhos contabilizados pelo scanner. O espaço realmente recuperável pode variar, especialmente para arquivos com vários links físicos.

### Exclusões e cancelamento

Abra **Exclusões…** na barra de ferramentas. A regra padrão ignora `Library/CloudStorage` em qualquer volume e mantém `Library/Mobile Documents` na análise. Desative a regra para incluir provedores como Dropbox ou para excluir apenas um deles pelo caminho completo.

Use **Adicionar pastas…** para escolher uma ou mais pastas. O botão de menos remove uma exclusão. As preferências ficam salvas neste Mac e valem a partir da próxima análise. Pastas de mesmo nome em outros caminhos continuam incluídas. Selecionar diretamente uma pasta excluída permite analisá-la. Nenhum arquivo é apagado.

Quando houver exclusões, o aplicativo mostra **Total parcial**. Clique em **Pastas ignoradas** para consultar os caminhos. A contagem e o tamanho excluem essas pastas e todo o conteúdo delas, inclusive arquivos disponíveis localmente. As exclusões aparecem separadas das falhas de leitura.

Após 10 segundos sem atualização, a interface mostra a **Última pasta conhecida**, o tempo de espera e, em Debug, a última operação registrada. Esses detalhes desaparecem quando a análise volta a avançar. A pasta exibida é uma pista. O sistema pode estar aguardando o próximo item. Abra **Exclusões…** para adicionar a pasta sugerida sem precisar navegar até ela.

**Cancelar** solicita a interrupção. Se o macOS estiver aguardando uma leitura síncrona, a tarefa pode continuar pendente até a chamada retornar. O aviso permanece enquanto houver tarefas pendentes, inclusive durante outra análise. Para encerrar todas as tarefas do aplicativo, saia com **⌘Q**.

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

### Como o scanner funciona

O [scanner](TreeSizeMac/DiskScanner.swift) usa **Swift e Foundation** para consultar os metadados que o macOS fornece sobre cada item. Ele calcula os totais em uma única passagem pela árvore, sem ler o conteúdo dos arquivos. Toda a varredura usa APIs nativas, sem bibliotecas de terceiros.

#### Leitura das pastas

1. O scanner solicita acesso à pasta escolhida com `startAccessingSecurityScopedResource()`. Se obtiver esse acesso, libera-o ao sair da função, inclusive em caso de erro ou cancelamento.
2. O `FileManager` cria um enumerador que percorre as pastas em profundidade. O parâmetro `includingPropertiesForKeys` indica quais metadados a Foundation pode buscar em lote. A varredura inclui itens ocultos e o conteúdo de pacotes, como bibliotecas de fotos.
3. Para cada URL, o scanner consulta `resourceValues(forKeys:)` para identificar o tipo de item, os tamanhos disponíveis e a quantidade de links físicos. Ao encontrar uma pasta excluída, chama `skipDescendants()` para pular todo o seu conteúdo.

#### Cálculo do espaço ocupado

O scanner usa o primeiro valor disponível nesta ordem.

| Prioridade | Propriedade de `URLResourceValues` | Valor usado |
| --- | --- | --- |
| 1 | `totalFileAllocatedSize` | Espaço total alocado para o arquivo, incluindo metadados associados |
| 2 | `fileAllocatedSize` | Espaço alocado para os dados do arquivo |
| 3 | `fileSize` | Tamanho lógico em bytes, registrado como estimativa |

Se nenhum tamanho estiver disponível, o scanner registra uma falha de leitura e deixa o item fora dos totais.

Quando `linkCount` é maior que 1, o scanner consulta o `fileResourceIdentifier` e guarda os identificadores em um `Set`. O primeiro caminho encontrado recebe o tamanho do arquivo. Os demais caminhos com o mesmo identificador continuam na contagem de arquivos, mas somam zero bytes. Se o identificador estiver indisponível, o scanner soma o tamanho e registra uma estimativa.

#### Montagem da árvore e progresso

Uma pilha mantém as pastas abertas durante a varredura. Ao sair de uma pasta, o scanner ordena os filhos por tamanho decrescente, desempata pelo nome e soma os bytes e a quantidade de arquivos à pasta pai. A árvore de objetos `DiskItem` fica em memória para que a [navegação](TreeSizeMac/ExplorerNavigation.swift) possa expandir pastas e reordenar os resultados sem repetir a varredura.

A [interface SwiftUI](TreeSizeMac/ContentView.swift) inicia a leitura em uma `Task.detached`. Cada análise percorre as pastas sequencialmente e envia atualizações ao `MainActor` com intervalo mínimo de 150 ms. Um `OSAllocatedUnfairLock` do módulo `os` protege a última pasta conhecida, que a interface pode consultar mesmo quando os totais param de mudar.

O cancelamento é cooperativo. O scanner verifica o pedido durante a enumeração e a ordenação. Se uma chamada síncrona ao sistema estiver em andamento, a tarefa precisa aguardar o retorno dessa chamada para encerrar.

### Diagnóstico de uma análise parada

Execute pelo Xcode em **Debug**. A versão Release gerada por `build.sh` não ativa o diagnóstico. Cada análise tem um UUID próprio. O monitor registra o estado a cada 5 segundos na categoria `Scan` do OSLog e em arquivo local. Se o console ocultar mensagens privadas, consulte o arquivo.

Quando a contagem parar, aguarde 15 segundos, clique em **Cancelar** e mantenha o app aberto por mais 15 segundos. No Finder, pressione **⇧⌘G** e cole o caminho abaixo.

```text
~/Library/Containers/com.home.andrehen.TreeSizeMac/Data/Library/Logs/TreeSizeMac/
```

Abra `scan.log`. Ao atingir cerca de 2 MiB, o arquivo passa a ser `scan.previous.log`, substituindo a cópia anterior. **Os arquivos contêm caminhos completos em texto simples.** Oculte nomes pessoais antes de compartilhar.

- `SKIPPED reason=cloudStorage` identifica a regra padrão e `SKIPPED reason=custom` identifica uma exclusão por caminho.
- `STALLED` indica que a mesma etapa está ativa há pelo menos 10 segundos. Em `nextObject`, `lastKnown` é o último item retornado ou a raiz inicial. O próximo item ainda é desconhecido.
- `CANCEL_REQUESTED` marca o pedido de cancelamento. `cancelPending` mostra há quanto tempo a tarefa ainda não retornou. Procure `WORKER_EXIT` com o mesmo UUID para confirmar o fim.
- `mainReplyAge` mede os segundos desde a última resposta da fila principal. Cerca de 5 segundos é habitual. `peakRSSMiB` é o pico de memória residente do processo desde a abertura do app.
- Se a espera persistir, pause no Xcode e execute `thread backtrace all` no LLDB para identificar a chamada em curso.

### Localização

Para adicionar um texto, crie uma chave semântica em [Localizable.xcstrings](TreeSizeMac/Localizable.xcstrings) e preencha os valores de `pt-BR` e `en-US`. Use o contexto seguido da finalidade, como em `scan.lastKnownFolder`. Para mudar apenas a redação, edite os valores e mantenha a chave.

O Xcode gera os símbolos de `LocalizedStringResource` durante a compilação. Use `Text(.scanLastKnownFolder)` para um texto simples e `Text(.summaryCounts(progress.folders, progress.files))` para os dois contadores, nessa ordem. Nos painéis do AppKit, use `locale.appString(.scanStart)` para respeitar o idioma escolhido no aplicativo.

### Testes

Execute os três programas de teste na raiz do repositório, com o Xcode instalado.

```sh
test_dir=$(mktemp -d)
swiftc -O TreeSizeMac/DiskScanner.swift TreeSizeMac/ScanDiagnostics.swift Tests/ScannerTests.swift \
  -o "$test_dir/scanner" && "$test_dir/scanner"
swiftc TreeSizeMac/DiskScanner.swift TreeSizeMac/ScanDiagnostics.swift TreeSizeMac/ExplorerNavigation.swift \
  Tests/ExplorerNavigationTests.swift -o "$test_dir/navigation" && "$test_dir/navigation"
swiftc -D DEBUG TreeSizeMac/DiskScanner.swift TreeSizeMac/ScanDiagnostics.swift Tests/DiagnosticsTests.swift \
  -o "$test_dir/diagnostics" && "$test_dir/diagnostics"
```

Os testes cobrem totais recursivos, links, falhas de leitura, cancelamento, detecção de espera após cancelamento, navegação, ordenação e resolução de caminhos para o Finder.

## Melhorias futuras

- **Leitura paralela controlada** — testar a varredura simultânea de diretórios independentes com diferentes limites de concorrência.
- **APIs de baixo nível do macOS** — avaliar o uso de `getattrlistbulk` para obter metadados em lote e comparar o desempenho com o método atual.
- **Consumo de memória** — medir e reduzir a memória usada para representar árvores com milhões de arquivos.
- **Benchmark integrado** — exibir a média de arquivos processados por segundo ao lado do tempo total de leitura.
